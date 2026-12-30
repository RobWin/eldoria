--!strict
-- Tests for the race selection screen: the pure RaceSelectLayout (rectangles for desktop, phone landscape and
-- portrait, the gamepad graph, the figure camera, the Continue decision) and source guards for
-- EldoriaRaceUI.client.luau and RaceSelectHall.luau.
-- Subject: { layout = RaceSelectLayout, read = fs.readFile, figures = RobeliorRaceFigureManifest,
-- human = KitManifestRobeliorHumanM }.
type Case = { name: string, run: (any) -> () }

local UI = "src/client/EldoriaRaceUI.client.luau"
local HALL = "src/client/RaceSelectHall.luau"

local function check(condition: any, message: string?)
	if not condition then
		error(message or "assertion failed", 2)
	end
end

local function has(text: string, needle: string): boolean
	return string.find(text, needle, 1, true) ~= nil
end

local function count(text: string, needle: string): number
	local n, at = 0, 1
	while true do
		local found = string.find(text, needle, at, true)
		if not found then
			return n
		end
		n += 1
		at = found + #needle
	end
end

-- The 8 corners of a box given as centre and size.
local function boxCorners(centre: { number }, size: { number }): { any }
	local points = {}
	for _, x in { -0.5, 0.5 } do
		for _, y in { -0.5, 0.5 } do
			for _, z in { -0.5, 0.5 } do
				table.insert(points, {
					x = centre[1] + x * size[1],
					y = centre[2] + y * size[2],
					z = centre[3] + z * size[3],
				})
			end
		end
	end
	return points
end

-- The head meshes of the published figure of a race (skull centre at the origin): boxes, skull, highest point.
local function headOf(s: any, race: string): ({ any }, any, number)
	local boxes, meshes, height = {}, {}, 0
	if race == "Human" then
		-- What an unchosen male human wears on the head, and the fullest beard on top of it.
		local kit = s.human
		for _, slot in { "face", "hairstyle" } do
			for _, key in kit.slots[slot].options[kit.slots[slot].default].meshes do
				table.insert(meshes, { kit.meshes[key].offset, kit.meshes[key].size })
			end
		end
		local beard = kit.meshes["beard__human_m_full__Head__hair"]
		table.insert(meshes, { beard.offset, beard.size })
		height = kit.body.Head.size[2]
	else
		for _, entry in s.figures.races do
			if entry.id == "robelior_" .. string.lower(race) .. (if race == "Elf" then "_m" else "") then
				for key, spec in entry.presets[1].mesh do
					if key == "Head" or string.find(key, "^Head__%d+$") then
						table.insert(meshes, spec)
					end
				end
				height = entry.body.Head.size[2]
			end
		end
	end
	assert(#meshes > 0 and height > 0, race .. ": no head data")
	local top = -math.huge
	for _, spec in meshes do
		top = math.max(top, spec[1][2] + spec[2][2] / 2)
		table.insert(boxes, boxCorners(spec[1], spec[2]))
	end
	return boxes, { x = 0, y = 0, z = 0, h = height }, top
end

-- How far the head reaches out of a 40 degree camera's picture: the largest |ndc| of the corners above the chin
-- (lower ones cut off there), against the picture's half height and half width. 1 is the edge.
local function reach(position: any, target: any, boxes: { any }, head: any, aspect: number): (number, number)
	local fx, fy, fz = target.x - position.x, target.y - position.y, target.z - position.z
	local length = math.sqrt(fx * fx + fy * fy + fz * fz)
	fx, fy, fz = fx / length, fy / length, fz / length
	local flat = math.sqrt(fx * fx + fz * fz)
	local rx, rz = -fz / flat, fx / flat
	local ux, uy, uz = -rz * fy, rz * fx - rx * fz, rx * fy
	local half = math.tan(math.rad(40) / 2)
	local vertical, horizontal = 0, 0
	local chin = head.y - head.h / 2
	for _, box in boxes do
		local highest = -math.huge
		for _, p in box do
			highest = math.max(highest, p.y)
		end
		if highest <= chin then
			continue
		end
		for _, p in box do
			local x, y, z = p.x - position.x, math.max(p.y, chin) - position.y, p.z - position.z
			local depth = x * fx + y * fy + z * fz
			vertical = math.max(vertical, math.abs(x * ux + y * uy + z * uz) / (depth * half))
			horizontal = math.max(horizontal, math.abs(x * rx + z * rz) / (depth * half * aspect))
		end
	end
	return vertical, horizontal
end

local VIEWPORTS = {
	{ name = "desktop 1920x1080", w = 1920, h = 1080 },
	{ name = "desktop 1280x720", w = 1280, h = 720 },
	{ name = "laptop 1366x768", w = 1366, h = 768 },
	{ name = "ultrawide 2560x1080", w = 2560, h = 1080 },
	{ name = "phone landscape 844x390", w = 844, h = 390 },
	{ name = "phone landscape 667x375", w = 667, h = 375 },
	{ name = "phone portrait 390x844", w = 390, h = 844 },
	{ name = "phone portrait 360x640", w = 360, h = 640 },
	{ name = "phone portrait 388x762", w = 388, h = 762 },
	{ name = "tablet portrait 768x1024", w = 768, h = 1024 },
}

local function overlaps(a: any, b: any): boolean
	return a.x < b.x + b.w and b.x < a.x + a.w and a.y < b.y + b.h and b.y < a.y + a.h
end

local function inside(r: any, w: number, h: number): boolean
	return r.x >= 0 and r.y >= 0 and r.x + r.w <= w and r.y + r.h <= h and r.w > 0 and r.h > 0
end

local function contains(outer: any, inner: any): boolean
	return inner.x >= outer.x
		and inner.y >= outer.y
		and inner.x + inner.w <= outer.x + outer.w
		and inner.y + inner.h <= outer.y + outer.h
end

-- Every element the player can hit or read, by name.
local function elements(layout: any): { [string]: any }
	local all: { [string]: any } = {
		title = layout.title,
		divider = layout.divider,
		continue = layout.continueButton,
		close = layout.closeButton,
	}
	for i, card in ipairs(layout.cards) do
		all["card" .. i] = card.rect
	end
	return all
end

local function center(r: any): (number, number)
	return r.x + r.w / 2, r.y + r.h / 2
end

local cases: { Case } = {
	{
		name = "race select layout: every viewport keeps targets big enough, on screen and apart",
		run = function(s)
			local L = s.layout
			for _, viewport in ipairs(VIEWPORTS) do
				for _, closable in ipairs({ false, true }) do
					local what = viewport.name .. (if closable then " closable" else "")
					local layout = L.compute(viewport.w, viewport.h, closable)
					check(layout.viewW == viewport.w and layout.viewH == viewport.h, what .. ": size echoed")
					check(#layout.cards == 4, what .. ": four cards")
					check((layout.closeButton ~= nil) == closable, what .. ": close only when closable")
					local all = elements(layout)
					local names = {}
					for name, r in pairs(all) do
						check(inside(r, viewport.w, viewport.h), what .. ": " .. name .. " is on screen")
						table.insert(names, name)
					end
					table.sort(names)
					for i = 1, #names do
						for j = i + 1, #names do
							check(
								not overlaps(all[names[i]], all[names[j]]),
								what .. ": " .. names[i] .. " overlaps " .. names[j]
							)
						end
					end
					-- Touch targets.
					local targets = { "card1", "card2", "card3", "card4", "continue" }
					if closable then
						table.insert(targets, "close")
					end
					for _, name in ipairs(targets) do
						check(
							all[name].w >= L.MIN_TOUCH and all[name].h >= L.MIN_TOUCH,
							what .. ": " .. name .. " is a touch target"
						)
					end
					-- Readable text, and a title text that fits its rectangle.
					local sizes = layout.textSizes
					check(sizes.name >= L.MIN_TEXT, what .. ": name text readable")
					check(sizes.title >= 20 and sizes.title <= layout.title.h, what .. ": title text fits")
					check(
						sizes.button >= 18 and sizes.button <= layout.continueButton.h,
						what .. ": button text"
					)
					-- Cards: portrait + plate fill the card, the shield badge overhangs the top right corner by a bounded
					-- amount (on screen, never over a neighbour), the plate fits its text.
					for i, card in ipairs(layout.cards) do
						check(contains(card.rect, card.portrait), what .. ": portrait in card " .. i)
						check(contains(card.rect, card.plate), what .. ": plate in card " .. i)
						local badge = card.badge
						check(inside(badge, viewport.w, viewport.h), what .. ": badge on screen, card " .. i)
						check(overlaps(badge, card.rect), what .. ": badge touches its card " .. i)
						check(
							badge.x + badge.w > card.rect.x + card.rect.w,
							what .. ": badge overhangs right " .. i
						)
						check(badge.y < card.rect.y, what .. ": badge overhangs the top " .. i)
						check(
							badge.x + badge.w - (card.rect.x + card.rect.w) <= badge.w * 0.5
								and card.rect.y - badge.y <= badge.w * 0.5,
							what .. ": badge overhang is bounded " .. i
						)
						check(
							badge.x >= card.rect.x + card.rect.w / 2,
							what .. ": badge in the right half " .. i
						)
						for j, other in ipairs(layout.cards) do
							if j ~= i then
								check(
									not overlaps(badge, other.rect),
									what .. ": badge " .. i .. " over card " .. j
								)
							end
						end
						check(
							not overlaps(badge, layout.continueButton),
							what .. ": badge apart from Continue"
						)
						check(not overlaps(badge, layout.title), what .. ": badge apart from the title")
						check(not overlaps(badge, layout.figure), what .. ": badge apart from the figure")
						check(not overlaps(card.portrait, card.plate), what .. ": portrait and plate apart")
						check(card.portrait.h + card.plate.h == card.rect.h, what .. ": nothing lost")
						check(card.plate.h >= sizes.name + 6, what .. ": plate holds the name")
						check(card.portrait.h >= 28, what .. ": the portrait is visible")
					end
					-- The figure has a real region of its own that never covers a card or Continue.
					check(inside(layout.figure, viewport.w, viewport.h), what .. ": figure region on screen")
					check(layout.figure.w >= 100 and layout.figure.h >= 150, what .. ": figure region usable")
					check(
						not overlaps(layout.figure, layout.continueButton),
						what .. ": figure apart from Continue"
					)
					if layout.mode == "landscape" then
						-- Beside Continue: the figure region runs down at least to the bottom of the button.
						check(
							layout.figure.y + layout.figure.h
								>= layout.continueButton.y + layout.continueButton.h,
							what .. ": figure extends down beside Continue"
						)
						check(
							layout.figure.x + layout.figure.w <= layout.continueButton.x,
							what .. ": figure left of Continue"
						)
					end
					for i, card in ipairs(layout.cards) do
						check(
							not overlaps(layout.figure, card.rect),
							what .. ": figure apart from card " .. i
						)
					end
					check(not overlaps(layout.figure, layout.title), what .. ": figure apart from the title")
				end
			end
		end,
	},
	{
		name = "race select layout: 2 x 2 in the order Human, Elf / Dwarf, Orc; mode follows the shape",
		run = function(s)
			local L = s.layout
			check(
				#L.ORDER == 4
					and L.ORDER[1] == "Human"
					and L.ORDER[2] == "Elf"
					and L.ORDER[3] == "Dwarf"
					and L.ORDER[4] == "Orc",
				"order"
			)
			for _, viewport in ipairs(VIEWPORTS) do
				local layout = L.compute(viewport.w, viewport.h, false)
				local c = layout.cards
				check(c[1].rect.y == c[2].rect.y and c[3].rect.y == c[4].rect.y, viewport.name .. ": rows")
				check(c[1].rect.x == c[3].rect.x and c[2].rect.x == c[4].rect.x, viewport.name .. ": columns")
				check(
					c[1].rect.x < c[2].rect.x and c[1].rect.y < c[3].rect.y,
					viewport.name .. ": reading order"
				)
				check(
					c[1].rect.w == c[2].rect.w and c[1].rect.h == c[3].rect.h,
					viewport.name .. ": equal card sizes"
				)
				check(
					layout.mode == (if viewport.w >= viewport.h then "landscape" else "portrait"),
					viewport.name .. ": mode"
				)
				if layout.mode == "landscape" then
					check(
						layout.figure.x > c[2].rect.x + c[2].rect.w,
						viewport.name .. ": figure right of cards"
					)
					check(
						layout.continueButton.x > c[2].rect.x + c[2].rect.w,
						viewport.name .. ": Continue right"
					)
				else
					check(
						layout.figure.y + layout.figure.h <= c[1].rect.y,
						viewport.name .. ": figure above cards"
					)
					check(
						layout.continueButton.y >= c[3].rect.y + c[3].rect.h,
						viewport.name .. ": Continue below"
					)
				end
			end
			-- Same input, same layout; another size, another layout (a resize recomputes).
			local a, b = L.compute(844, 390, true), L.compute(844, 390, true)
			check(a.cards[4].rect.x == b.cards[4].rect.x and a.figure.w == b.figure.w, "deterministic")
			local rotated = L.compute(390, 844, true)
			check(
				rotated.mode ~= a.mode and rotated.cards[1].rect.y ~= a.cards[1].rect.y,
				"rotation re-lays out"
			)
		end,
	},
	{
		name = "race select layout: bad sizes fall back, tiny sizes are raised, nothing is nil or NaN",
		run = function(s)
			local L = s.layout
			local inputs: { { any } } = {
				{ nil, nil },
				{ 0, 0 },
				{ -5, 10 },
				{ 0 / 0, 100 },
				{ math.huge, 100 },
				{ "wide", {} },
				{ 10, 10 },
			}
			for _, input in ipairs(inputs) do
				local layout = L.compute(input[1], input[2], "yes")
				check(layout.closeButton == nil, "a non-boolean closable is false")
				check(layout.viewW >= 240 and layout.viewH >= 240, "raised")
				for name, r in pairs(elements(layout)) do
					check(r.x == r.x and r.w == r.w and r.w > 0 and r.h > 0, "finite " .. name)
				end
			end
			local fallback = L.compute(nil, nil, false)
			check(fallback.viewW == 1280 and fallback.viewH == 720, "fallback 1280 x 720")
		end,
	},
	{
		name = "race select layout: Continue decision (nothing / close / send), initial pick, close button rule",
		run = function(s)
			local L = s.layout
			-- Hub: a new pick is sent once, the unchanged race just closes.
			check(L.confirm("hub", "Elf", "Orc") == "send", "hub new race")
			check(L.confirm("hub", "Elf", "Elf") == "close", "hub unchanged race fires nothing")
			check(L.confirm("hub", nil, "Human") == "send", "hub without a race")
			-- Sandbox: sent once while the player has no race.
			check(L.confirm("sandbox", nil, "Dwarf") == "send", "sandbox first choice")
			check(L.confirm("sandbox", "Dwarf", "Dwarf") == "nothing", "sandbox already has a race")
			check(L.confirm("sandbox", "Elf", "Orc") == "nothing", "sandbox never changes a race")
			-- Never in a realm; never with a bad pick.
			check(L.confirm("realm", nil, "Human") == "nothing", "realm")
			check(L.confirm("realm", "Elf", "Human") == "nothing", "realm with a race")
			local badPicks: { any } = { "Troll", "", 5, true }
			for _, bad in ipairs(badPicks) do
				check(L.confirm("hub", "Elf", bad) == "nothing", "bad pick hub " .. tostring(bad))
				check(L.confirm("sandbox", nil, bad) == "nothing", "bad pick sandbox " .. tostring(bad))
			end
			check(L.confirm("hub", "Elf", nil) == "nothing", "no pick")
			check(
				L.confirm(nil, nil, "Elf") == "nothing" and L.confirm("lobby", nil, "Elf") == "nothing",
				"role"
			)
			-- The pick starts at the current race, else Human.
			check(L.initialPick("Orc") == "Orc" and L.initialPick("Dwarf") == "Dwarf", "current race")
			check(L.initialPick(nil) == "Human" and L.initialPick("Troll") == "Human", "else Human")
			-- A close button needs the hub and an existing race.
			check(L.closable("hub", "Elf"), "hub with a race")
			check(not L.closable("hub", nil), "hub without a race")
			check(not L.closable("hub", "Troll"), "hub with an unknown race")
			check(not L.closable("sandbox", "Elf") and not L.closable("realm", "Elf"), "only the hub")
		end,
	},
	{
		name = "race select layout: gamepad graph reaches everything, points the right way and skips a hidden close button",
		run = function(s)
			local L = s.layout
			for _, viewport in ipairs(VIEWPORTS) do
				for _, closable in ipairs({ false, true }) do
					local what = viewport.name .. (if closable then " closable" else "")
					local layout = L.compute(viewport.w, viewport.h, closable)
					local nav = L.navigation(layout.mode, closable)
					local rects: { [string]: any } = {}
					for i, card in ipairs(layout.cards) do
						rects[L.cardId(i)] = card.rect
					end
					rects[L.CONTINUE_ID] = layout.continueButton
					if closable then
						rects[L.CLOSE_ID] = layout.closeButton
					end
					check((nav.close ~= nil) == closable, what .. ": close node only when closable")
					for id, neighbours in pairs(nav) do
						check(rects[id] ~= nil, what .. ": node " .. id .. " exists")
						local fromX, fromY = center(rects[id])
						for direction, target in pairs(neighbours) do
							check(
								rects[target] ~= nil,
								what .. ": " .. id .. " " .. direction .. " targets a hidden node"
							)
							check(target ~= id, what .. ": no self loop at " .. id)
							local toX, toY = center(rects[target])
							if direction == "up" then
								check(toY < fromY, what .. ": " .. id .. " up goes up")
							elseif direction == "down" then
								check(toY > fromY, what .. ": " .. id .. " down goes down")
							elseif direction == "left" then
								check(toX < fromX, what .. ": " .. id .. " left goes left")
							else
								check(toX > fromX, what .. ": " .. id .. " right goes right")
							end
						end
					end
					-- Everything can be reached from the first card.
					local seen: { [string]: boolean } = { card1 = true }
					local queue = { "card1" }
					while #queue > 0 do
						local id = table.remove(queue, 1) :: string
						for _, target in pairs(nav[id] or {}) do
							if not seen[target] then
								seen[target] = true
								table.insert(queue, target)
							end
						end
					end
					for id in pairs(rects) do
						check(seen[id], what .. ": " .. id .. " is reachable")
					end
					-- The way back exists: from Continue every card is reachable too.
					for id in pairs(rects) do
						local back: { [string]: boolean } = { continue = true }
						local pending = { "continue" }
						while #pending > 0 do
							local at = table.remove(pending, 1) :: string
							for _, target in pairs(nav[at] or {}) do
								if not back[target] then
									back[target] = true
									table.insert(pending, target)
								end
							end
						end
						check(back[id], what .. ": " .. id .. " is reachable from Continue")
					end
				end
			end
		end,
	},
	{
		name = "race select layout: the figure camera fills the region and centres it on every viewport",
		run = function(s)
			local L = s.layout
			local height, fov = 5.6, 40
			local half = math.tan(math.rad(fov) / 2)
			for _, viewport in ipairs(VIEWPORTS) do
				local layout = L.compute(viewport.w, viewport.h, false)
				local camera = L.figureCamera(viewport.w, viewport.h, layout.figure, height, fov)
				check(
					camera.distance > 1 and camera.distance == camera.distance,
					viewport.name .. ": distance"
				)
				if viewport.h > viewport.w then
					check(camera.pitch > 0 and camera.pitch <= 10, viewport.name .. ": portrait looks down")
					check(
						camera.eyeHeight >= 1,
						viewport.name
							.. ": camera stays above the floor ("
							.. tostring(camera.eyeHeight)
							.. ")"
					)
				else
					check(camera.pitch == 0, viewport.name .. ": landscape does not pitch")
				end
				-- Project the figure back: centre and extent in pixels.
				local scale = (layout.viewH / 2) / (half * camera.distance)
				local centerX = layout.viewW / 2 + camera.right * scale
				local centerY = layout.viewH / 2 - camera.up * scale
				local regionX, regionY = center(layout.figure)
				check(math.abs(centerX - regionX) < 0.01, viewport.name .. ": centred horizontally")
				check(math.abs(centerY - regionY) < 0.01, viewport.name .. ": centred vertically")
				local pixelsTall = height * scale
				local pixelsWide = height * 0.75 * scale
				check(pixelsTall <= layout.figure.h + 0.01, viewport.name .. ": not taller than the region")
				check(pixelsWide <= layout.figure.w + 0.01, viewport.name .. ": not wider than the region")
				check(
					pixelsTall >= layout.figure.h * 0.9 or pixelsWide >= layout.figure.w * 0.9,
					viewport.name .. ": fills the region"
				)
				if layout.mode == "landscape" then
					-- Beside Continue the figure is large but leaves headroom above the head.
					check(pixelsTall >= layout.viewH * 0.6, viewport.name .. ": large figure in landscape")
					check(pixelsTall <= layout.viewH * 0.85, viewport.name .. ": headroom above the figure")
				end
			end
			-- A wide figure (the dwarf holds his arms out) moves the camera back where the region is narrow.
			local region = { x = 0, y = 0, w = 373, h = 599 }
			local normal = L.figureCamera(1024, 768, region, 5.3, 40)
			local wide = L.figureCamera(1024, 768, region, 5.3, 40, 4.7)
			check(math.abs(wide.distance / normal.distance - 4.7 / (5.3 * 0.75)) < 1e-6, "wide figure")
			check(L.figureCamera(1024, 768, region, 5.3, 40, 1).distance == normal.distance, "narrow figure")
			local bad = L.figureCamera(0 / 0, nil, { x = 0, y = 0, w = 0, h = 0 }, -1, "x")
			check(bad.distance >= 1 and bad.right == bad.right and bad.up == bad.up, "bad input stays finite")
		end,
	},
	{
		name = "race select layout: hall camera pose round-trips and the decoration slots stay clear of the controls",
		run = function(s)
			local L = s.layout
			local height, fov = L.REF_FIGURE_HEIGHT, L.HALL_FOV
			for _, viewport in ipairs(VIEWPORTS) do
				local layout = L.compute(viewport.w, viewport.h, true)
				local framing = L.figureCamera(layout.viewW, layout.viewH, layout.figure, height, fov)
				local pose = L.pose(layout.viewW, layout.viewH, framing, height, fov)
				-- The figure's centre projects to the middle of its region.
				local fx, fy = L.project(pose, 0, height / 2, 0)
				local regionX, regionY = center(layout.figure)
				check(
					math.abs(fx - regionX) < 0.5 and math.abs(fy - regionY) < 0.5,
					viewport.name .. ": pose centre"
				)
				local ux, uy = L.unproject(pose, 123, 77, L.WALL_PLANE_Z)
				local px, py = L.project(pose, ux, uy, L.WALL_PLANE_Z)
				check(
					math.abs(px - 123) < 0.01 and math.abs(py - 77) < 0.01,
					viewport.name .. ": project/unproject"
				)

				local slots = L.hallSlots(layout)
				check(
					#slots >= 3,
					viewport.name .. ": at least three decorations are visible, got " .. #slots
				)
				local body = L.figureBody(layout)
				local seen: { [string]: boolean } = {}
				for i, slot in ipairs(slots) do
					check(not seen[slot.id], viewport.name .. ": slot once " .. slot.id)
					seen[slot.id] = true
					local r = { x = slot.x - slot.w / 2, y = slot.y - slot.h / 2, w = slot.w, h = slot.h }
					check(inside(r, viewport.w, viewport.h), viewport.name .. ": " .. slot.id .. " on screen")
					check(
						slot.k > 0 and slot.k <= 1 and slot.h >= 36,
						viewport.name .. ": " .. slot.id .. " scale"
					)
					for name, other in pairs(elements(layout)) do
						check(
							not overlaps(r, other),
							viewport.name .. ": " .. slot.id .. " hidden behind " .. name
						)
					end
					for j, card in ipairs(layout.cards) do
						check(
							not overlaps(r, card.badge),
							viewport.name .. ": " .. slot.id .. " behind badge " .. j
						)
					end
					local x0, x1 = math.max(r.x, body.x), math.min(r.x + r.w, body.x + body.w)
					local y0, y1 = math.max(r.y, body.y), math.min(r.y + r.h, body.y + body.h)
					local covered = if x1 > x0 and y1 > y0 then (x1 - x0) * (y1 - y0) else 0
					check(
						covered <= 0.351 * r.w * r.h,
						viewport.name .. ": " .. slot.id .. " mostly behind the figure"
					)
					for j = i + 1, #slots do
						local o = slots[j]
						local other = { x = o.x - o.w / 2, y = o.y - o.h / 2, w = o.w, h = o.h }
						check(
							not overlaps(r, other),
							viewport.name .. ": " .. slot.id .. " overlaps " .. o.id
						)
					end
				end
				-- Same input, same slots.
				local again = L.hallSlots(layout)
				check(#again == #slots and again[1].x == slots[1].x, viewport.name .. ": deterministic")
			end
			-- The big desktop and phone landscape views show the main pieces.
			for _, viewport in ipairs({ VIEWPORTS[1], VIEWPORTS[2], VIEWPORTS[5] }) do
				local ids: { [string]: boolean } = {}
				for _, slot in ipairs(L.hallSlots(L.compute(viewport.w, viewport.h, false))) do
					ids[slot.id] = true
				end
				check(
					ids.window and ids.banner and ids.armour,
					viewport.name .. ": window, banner and armour stand shown"
				)
			end
		end,
	},
	{
		name = "race select screen wiring: pick apart from the current race, Continue decides, one send",
		run = function(s)
			local ui = s.read(UI)
			check(has(ui, "RaceSelectLayout.confirm("), "Continue goes through the pure decision")
			check(has(ui, "RaceSelectLayout.initialPick("), "the pick starts from the current race")
			check(has(ui, "RaceSelectLayout.compute("), "rectangles come from the pure layout")
			check(has(ui, "RaceSelectLayout.navigation("), "gamepad graph comes from the pure layout")
			check(count(ui, "SelectRace:FireServer(") == 1, "SelectRace is fired from exactly one place")
			check(has(ui, "player:GetAttribute(LoadReadiness.RACE_ATTRIBUTE)"), "current race")
			-- A card only picks; the refresh loop must not touch the pick.
			local cardHandler = string.match(ui, "card%.button%.Activated:Connect%(function%(%)(.-)\n\tend%)")
			check(cardHandler ~= nil, "card handler found")
			check(
				not has(cardHandler :: string, "FireServer") and has(cardHandler :: string, "setPick("),
				"a card only selects"
			)
			local refreshBody = string.match(ui, "\nfunction refresh%(%)(.-)\nend\n")
			check(refreshBody ~= nil, "refresh found")
			check(not has(refreshBody :: string, "pick ="), "the refresh never assigns the pick")
			check(not has(refreshBody :: string, "setPick("), "the refresh never picks")
			-- The close button and its binding exist only for a player with a race.
			check(has(ui, "RaceSelectLayout.closable(role"), "close button rule is the pure one")
			check(has(ui, '"EldoriaRaceSelectClose"'), "named action")
			check(has(ui, "ContextActionService:BindActionAtPriority("), "ButtonB bound with a priority")
			check(has(ui, "Enum.ContextActionPriority.High.Value"), "high priority")
			check(has(ui, "Enum.ContextActionResult.Sink"), "ButtonB is sunk, so dodge never fires")
			check(has(ui, "Enum.KeyCode.ButtonB"), "ButtonB")
			check(has(ui, "ContextActionService:UnbindAction("), "unbound again")
			check(count(ui, "BindActionAtPriority(") == 1, "one bind site")
			check(has(ui, "if wantBinding == actionBound then"), "bound and unbound only on a change")
			-- Gamepad focus: only at the open, only for a gamepad, cleared again inside this gui.
			check(has(ui, "Enum.PreferredInput.Gamepad"), "gamepad check")
			check(count(ui, "GuiService.SelectedObject =") == 2, "selected once at open, cleared once")
			check(has(ui, "selected:IsDescendantOf(gui)"), "only clears its own selection")
			check(has(ui, "NextSelectionUp"), "explicit navigation")
			check(has(ui, "SelectionImageObject"), "visible selection highlight")
			-- Two gui layers: the inset one with the screen, the backdrop that fills the whole screen.
			check(has(ui, 'gui.Name = "EldoriaRaceSelect"'), "main gui name kept")
			check(has(ui, "gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets"), "safe insets")
			check(has(ui, "backdrop.ScreenInsets = Enum.ScreenInsets.None"), "full bleed backdrop")
			check(has(ui, "backdrop:Destroy()"), "backdrop destroyed with the screen")
			local destroying = string.match(ui, "gui%.Destroying:Connect%(function%(%)(.-)\nend%)")
			check(destroying ~= nil, "destroying handler found")
			local body = destroying :: string
			for _, needle in ipairs({
				"backdrop:Destroy()",
				"UnbindAction(",
				"connection:Disconnect()",
				"clearFocus()",
			}) do
				check(has(body, needle), "released on destroy: " .. needle)
			end
			-- Attributes still drive the screen (LoadReadiness gating); the cursor tag stays.
			check(has(ui, "CollectionService:AddTag(overlay"), "cursor panel tag")
			check(has(ui, "gui.AbsoluteSize"), "re-lays out from the real size")
			check(has(ui, 'gui:GetPropertyChangedSignal("AbsoluteSize")'), "re-lays out on a size change")
			check(has(ui, '"race.preview_unavailable"'), "the preview fallback stays")
			check(has(ui, 'child:IsA("BodyColors")'), "preview rigs drop BodyColors so race colours show")
			check(not has(ui, "face.png"), "no built-in face decal on the MeshPart head")
			check(has(ui, 'model.Name = "PreviewFace"'), "preview heads get a toy face model")
			check(has(ui, '"PreviewEyeL"') and has(ui, '"PreviewBrowL"'), "toy face has eyes and brows")
			check(has(ui, 'FindFirstChildOfClass("Decal")'), "the face is added only without a Decal")
			check(has(ui, "pcall(addToyFace, r)"), "the face is built after dressing")
			check(
				has(ui, '"BrowRidge"') and has(ui, '"Beard"'),
				"face skips brows and mouth on race features"
			)
		end,
	},
	{
		name = "race select portraits: the whole head of every race's figure is in the card picture",
		run = function(s)
			local L = s.layout
			local aspect = L.MIN_PORTRAIT_ASPECT
			for _, race in ipairs(L.ORDER) do
				local boxes, head, top = headOf(s, race)
				-- The framing before portraitFit: sized on the plane of the head, blind to the depth of its pieces.
				local oldTop, bottom = math.min(top, head.h * 1.1), -head.h * 1.45
				local distance = (oldTop - bottom) * 1.06 / 2 / math.tan(math.rad(40) / 2)
				local target = { x = 0, y = (oldTop + bottom) / 2, z = 0 }
				local position = { x = distance * 0.08, y = target.y + distance * 0.02, z = -distance }
				local oldVertical = reach(position, target, boxes, head, aspect)
				if race == "Elf" or race == "Dwarf" then
					check(oldVertical > 1, race .. ": the old framing cuts the head, " .. oldVertical)
				end

				local fit = L.portraitFit(head, boxes, top, 40, aspect)
				local vertical, horizontal = reach(fit.position, fit.target, boxes, head, aspect)
				check(vertical <= 1, race .. ": head inside top and bottom, " .. vertical)
				check(horizontal <= 1, race .. ": head inside left and right, " .. horizontal)
				-- The face stays large: the camera is not much farther than before, and the chest is still shown.
				local newDistance = fit.target.z - fit.position.z
				check(
					newDistance < distance * 1.3,
					race .. ": camera close enough, " .. newDistance / distance
				)
				local low = reach(fit.position, fit.target, {
					{ { x = 0, y = bottom, z = 0 } },
				}, { x = 0, y = 0, z = 0, h = math.huge }, aspect)
				check(low <= 1, race .. ": upper chest in the picture")
				-- A long beard or braid wholly below the chin, far in front, changes nothing.
				local with = table.clone(boxes)
				table.insert(
					with,
					boxCorners({ 0, -head.h * 2, -head.h * 2 }, { head.h * 4, head.h, head.h })
				)
				local same = L.portraitFit(head, with, top, 40, aspect)
				check(same.position.z == fit.position.z, race .. ": hanging beard ignored")
			end
			-- No card's picture is narrower than the framing assumes.
			for w = 320, 2560, 40 do
				for h = 320, 1440, 40 do
					local card = L.compute(w, h, true).cards[1]
					local ratio = (card.portrait.w - 6) / (card.portrait.h - 3)
					check(ratio >= aspect, `{w}x{h}: portrait aspect {ratio}`)
				end
			end
		end,
	},
	{
		name = "race select portraits: head meshes and loose head pieces are told from gear",
		run = function(s)
			local L = s.layout
			for _, name in
				{
					"Skin_Head",
					"Skin_Head__3",
					"Skin_face__human_m_smile__Head__skin",
					"Skin_hairstyle__human_m_tousled__Head__hair",
				}
			do
				check(L.isHeadMesh(name), name)
			end
			for _, name in { "Head", "Skin_UpperTorso", "Skin_body__base__UpperTorso__skin", "Quiver" } do
				check(not L.isHeadMesh(name), name)
			end
			local head = { x = 0, y = 5, z = 0, h = 1.2 }
			check(L.isHeadPiece(head, { x = 0.7, y = 5.8, z = 0 }, 0.6), "horn")
			check(not L.isHeadPiece(head, { x = 0.4, y = 3.8, z = 0.8 }, 1.8), "quiver on the back")
			check(not L.isHeadPiece(head, { x = 2.5, y = 5, z = 0 }, 1), "weapon at the side")
			check(not L.isHeadPiece(head, { x = 0, y = 5, z = 0 }, 6), "something huge")
			check(has(s.read(UI), "RaceSelectLayout.portraitFit("), "the screen frames with it")
		end,
	},
	{
		name = "race select hall: Parts only in a ViewportFrame, no lights, no assets, aimed by the pure camera",
		run = function(s)
			local hall = s.read(HALL)
			check(has(hall, "RaceSelectLayout.figureCamera("), "camera from the pure rules")
			for _, forbidden in ipairs({
				"PointLight",
				"SpotLight",
				"SurfaceLight",
				"SurfaceGui",
				"rbxassetid",
				"MeshId",
			}) do
				check(not has(hall, 'Instance.new("' .. forbidden), "no " .. forbidden)
			end
			check(not has(hall, "rbxassetid://"), "no asset id")
			check(not has(hall, "LoadAsset") and not has(hall, "InsertService"), "nothing is loaded")
			check(has(hall, "CastShadow = false"), "no shadows")
			check(has(hall, "Enum.Material.Neon"), "glow is faked with neon parts")
			local ui = s.read(UI)
			check(not has(ui, "rbxassetid"), "the screen uploads and loads nothing")
		end,
	},
}

return cases
