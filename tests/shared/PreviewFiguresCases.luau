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

add("Human has the uploaded asset and the target height", function(ctx)
	local row = ctx.rules.get("Human")
	assert(row.assetId == 138255623344970, "asset id")
	assert(row.heightStuds == 6.3262, "height")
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

add("scaleFor gives the imported 0.28 figure about 3.57 and rejects bad numbers", function(ctx)
	local rules = ctx.rules
	local measured = 6.3262 / 3.5714
	local scale = rules.scaleFor(6.3262, measured)
	assert(scale and math.abs(scale - 3.5714) < 1e-6, "scale")
	for _, bad in { 0, -1, 0 / 0, math.huge } do
		assert(rules.scaleFor(6.3262, bad) == nil, "measured " .. tostring(bad))
		assert(rules.scaleFor(bad, 2) == nil, "height " .. tostring(bad))
	end
	assert(rules.scaleFor(6.3262, 1e-9) == nil, "scale far too big")
	assert(rules.scaleFor(0.001, 100) == nil, "scale far too small")
	assert(rules.scaleFor("x", 2) == nil, "type")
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
