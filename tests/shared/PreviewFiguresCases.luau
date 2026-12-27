--!strict
-- Tests for the uploaded race-selection figure: the pure rules and the source pins of the server hook and the client
-- swap. No Studio run: replication, ContentProvider preload, the look in the ViewportFrame are NOT covered.
-- Subject: { rules, read(path) -> string }.
type Case = { name: string, run: (any) -> () }

local cases: { Case } = {}
local function add(name: string, run: (any) -> ())
	table.insert(cases, { name = name, run = run })
end

local function has(text: string, needle: string): boolean
	return string.find(text, needle, 1, true) ~= nil
end

local function entries(rules: any): { any }
	local list = {}
	for _, name in rules.PART_NAMES do
		table.insert(list, { name = name, isMeshPart = true })
	end
	return list
end

add("Human has the uploaded asset and no per-version height", function(ctx)
	local row = ctx.rules.get("Human")
	assert(row.assetId == 138255623344970, "asset id")
	assert(row.heightStuds == nil, "no stored height")
	assert(
		ctx.rules.get("Elf") == nil and ctx.rules.get("Dwarf") == nil and ctx.rules.get("Orc") == nil,
		"only Human"
	)
	assert(ctx.rules.get(5) == nil and ctx.rules.get(nil) == nil, "bad race ids")
	assert(#ctx.rules.PART_NAMES == 15, "15 R15 parts")
end)

add("validateParts accepts exactly the 15 MeshParts", function(ctx)
	local ok = ctx.rules.validateParts(entries(ctx.rules))
	assert(ok, "complete set")
end)

add("validateParts rejects missing, duplicate, extra and non-mesh parts", function(ctx)
	local rules = ctx.rules
	local missing = entries(rules)
	table.remove(missing)
	assert(not rules.validateParts(missing), "missing")
	local duplicate = entries(rules)
	duplicate[15] = { name = "Head", isMeshPart = true }
	assert(not rules.validateParts(duplicate), "duplicate")
	local extra = entries(rules)
	table.insert(extra, { name = "Hat", isMeshPart = true })
	assert(not rules.validateParts(extra), "extra")
	local plain = entries(rules)
	plain[3].isMeshPart = false
	assert(not rules.validateParts(plain), "not a MeshPart")
	assert(not rules.validateParts(nil) and not rules.validateParts({}), "empty")
end)

add("validateParts accepts splits <base>__N (N 2 to 4), each once, and rejects bad ones", function(ctx)
	local rules = ctx.rules
	local function with(...: string)
		local list = entries(rules)
		for _, name in { ... } do
			table.insert(list, { name = name, isMeshPart = true })
		end
		return list
	end
	assert(rules.validateParts(with("Head__2")), "Head__2")
	assert(rules.validateParts(with("Head__2", "Head__3", "Head__4", "LeftHand__2")), "several")
	for _, bad in
		{ "Head__1", "Head__5", "Head__02", "Head__", "Head__x", "Hat__2", "Head_2", "__2", "Head__2__2" }
	do
		assert(not rules.validateParts(with(bad)), "rejected " .. bad)
	end
	assert(not rules.validateParts(with("Head__2", "Head__2")), "duplicate split")
	local noBase = with("Head__2")
	table.remove(noBase, 1) -- Head itself
	assert(not rules.validateParts(noBase), "split without base")
	local plain = with("Head__2")
	plain[16].isMeshPart = false
	assert(not rules.validateParts(plain), "split not a MeshPart")
end)

add("expectedCount accepts only integers from 15 to 60", function(ctx)
	local rules = ctx.rules
	assert(
		rules.expectedCount(15) == 15 and rules.expectedCount(16) == 16 and rules.expectedCount(60) == 60,
		"ok"
	)
	local badValues: { any } = { 14, 61, 15.5, 0 / 0, math.huge, "16", true }
	for _, bad in badValues do
		assert(rules.expectedCount(bad) == nil, "bad " .. tostring(bad))
	end
	assert(rules.expectedCount(nil) == nil, "missing")
end)

local function measure(height: number, left: number, right: number, headY: number?): any
	return {
		height = height,
		headY = headY or height * 0.8,
		footY = height * 0.05,
		leftFootX = left,
		rightFootX = right,
	}
end

add("fit picks the import factor that gives 4 to 9 studs", function(ctx)
	local rules = ctx.rules
	local v2 = rules.fit(measure(6.3262 * 0.28, -0.163, 0.163))
	assert(v2 and math.abs(v2.scale - 1 / 0.28) < 1e-9 and v2.rotate == false, "v2 at 0.28")
	local v3 = rules.fit(measure(6.3797 * 0.28, -0.163, 0.163))
	assert(v3 and math.abs(v3.scale * 6.3797 * 0.28 - 6.3797) < 1e-9, "v3 at 0.28")
	local unit = rules.fit(measure(6.3262, -0.5, 0.5))
	assert(unit and unit.scale == 1, "import at scale 1")
	for _, bad in { 0, -1, 0 / 0, math.huge, 3.9, 9.1, 1.0, 20, 1e-9 } do
		assert(rules.fit(measure(bad, -0.2, 0.2)) == nil, "height " .. tostring(bad))
	end
	assert(rules.fit(nil) == nil and rules.fit({}) == nil, "no measurement")
end)

add("fit: foot order decides the turn, sideways and lying figures are rejected", function(ctx)
	local rules = ctx.rules
	local turned = rules.fit(measure(6, 0.163, -0.163))
	assert(turned and turned.rotate == true, "left foot at +x: turn")
	assert(rules.fit(measure(6, 0.005, -0.005)) == nil, "sideways")
	assert(rules.fit(measure(6, 0.01, 0)) == nil, "exactly the epsilon is sideways")
	assert(rules.fit(measure(6, -0.011, 0)) ~= nil, "just beyond the epsilon")
	assert(rules.fit(measure(6, -0.2, 0.2, 6 * 0.05 + 2.99)) == nil, "head below half the height")
	assert(rules.fit(measure(6, -0.2, 0.2, 6 * 0.05 + 3)) ~= nil, "head at half the height")
end)

add("server hook: publisher is started in a pcall, the script keeps running", function(ctx)
	local server = ctx.read("src/server/EldoriaRaceSystem.server.luau")
	assert(has(server, "require(script.Parent.PreviewFigurePublisher).start()"), "publisher started")
	local at = string.find(server, "PreviewFigurePublisher", 1, true) :: number
	assert(has(string.sub(server, math.max(1, at - 80), at), "pcall"), "inside a pcall")
end)

add("client swap: watches the folder, validates, preloads, replaces portrait and figure", function(ctx)
	local ui = ctx.read("src/client/EldoriaRaceUI.client.luau")
	for _, needle in
		{
			"PreviewFigures.FOLDER_NAME",
			"folder.ChildAdded:Connect(consider)",
			"model.ChildAdded:Connect(",
			"PreviewFigures.validateParts(",
			"PreviewFigures.CLIENT_WAIT_SECONDS",
			"ContentProvider:PreloadAsync(",
			"PreviewFigures.PRELOAD_SECONDS",
			"templates[raceId] = model",
			"framePortrait(card, clone)",
			"oldPortrait:Destroy()",
			"oldFigure.model:Destroy()",
			"figures[raceId] = nil",
			"showFigure()",
			"table.insert(connections, connection)",
		}
	do
		assert(has(ui, needle), "client pin: " .. needle)
	end
	assert(not has(ui, "rbxassetid"), "no asset id in the client")
end)

add("client ordering: model first or rig first, the model always wins", function(ctx)
	local ui = ctx.read("src/client/EldoriaRaceUI.client.luau")
	assert(has(ui, "humanModelApplied = true"), "flag set on swap")
	-- Rig result after the model: the guard sits before both the success and the failure branch.
	local guard = string.find(ui, 'if raceId == "Human" and humanModelApplied then', 1, true)
	local success = string.find(ui, "templates[raceId] = rig", 1, true)
	local failure = string.find(ui, "failed[raceId] = true", 1, true)
	assert(guard and success and failure, "markers found")
	assert(guard < success and guard < failure, "guard before the rig result is used")
	-- Rig failed before the model: all three failure marks are cleared.
	local apply = string.match(ui, "local function applyPreviewModel(.-)\nend\n")
	assert(apply, "applyPreviewModel found")
	for _, needle in { "failed[raceId] = nil", 'FindFirstChild("RaceIcon")', "card.placeholder:Destroy()" } do
		assert(has(apply, needle), "cleared on swap: " .. needle)
	end
end)

add("client: no appearance, dressing, toy face or clothing hiding for the uploaded model", function(ctx)
	local ui = ctx.read("src/client/EldoriaRaceUI.client.luau")
	local from = string.find(ui, "-- Uploaded Human figure:", 1, true) :: number
	local to = string.find(ui, "-- Connections and clean-up", 1, true) :: number
	assert(from and to and from < to, "section found")
	local section = string.sub(ui, from, to)
	for _, forbidden in
		{ "ApplyRaceAppearance", "dressPreview", "addToyFace", "PREVIEW_CLOTHING", "Transparency" }
	do
		assert(not has(section, forbidden), "not in the model section: " .. forbidden)
	end
end)

add("client: warm-clone refresh resolves state at fire time and cleans up", function(ctx)
	local ui = ctx.read("src/client/EldoriaRaceUI.client.luau")
	local run = string.match(ui, "local function startHumanRefresh%(%)(.-)\nend\n")
	assert(run, "startHumanRefresh found")
	assert(not has(run, "startHumanRefresh()"), "never called from inside the run")
	for _, needle in
		{
			"stopHumanRefresh()",
			"warm.Parent = workspace",
			"CFrame.new(0, HUMAN_WARM_HEIGHT, 0)",
			"part.CanCollide = false",
			"part.CanTouch = false",
			"part.CanQuery = false",
			"part.CastShadow = false",
			"part.Anchored = true",
			"if shown and gui.Parent then",
			"local figure = figures.Human",
			"if figure and figureShown == figure.model then",
			"portrait.Parent == card.portrait",
			"done:Destroy()",
		}
	do
		assert(has(run, needle), "refresh pin: " .. needle)
	end
	assert(has(ui, "local HUMAN_REFRESH_AT = { 2, 6, 15 }"), "refresh times")
	assert(
		has(ui, "task.cancel(thread)") and has(ui, "warm:Destroy() -- a cancelled thread"),
		"cancel and destroy"
	)
	local setShownBody = string.match(ui, "local function setShown%(.-\nend\n")
	assert(setShownBody, "setShown found")
	assert(has(setShownBody, "if humanModelApplied then\n\t\t\tstartHumanRefresh()"), "started on show")
	assert(has(setShownBody, "stopHumanRefresh()"), "stopped on hide")
	local apply = string.match(ui, "local function applyPreviewModel(.-)\nend\n")
	assert(apply and has(apply, "if shown then\n\t\tstartHumanRefresh()"), "started when applied while shown")
	local destroying = string.match(ui, "gui%.Destroying:Connect%(function%(%)(.-)\nend%)")
	assert(destroying and has(destroying, "stopHumanRefresh()"), "stopped on destroy")
end)

return cases
