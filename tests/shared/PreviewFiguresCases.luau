--!strict
-- Tests for the race-selection figures: the pure rules and the source pins of the server hook and the client swap.
-- No Studio run: replication, ContentProvider preload and the look in the ViewportFrame are NOT covered.
-- Subject: { rules, read(path) -> string }.
type Case = { name: string, run: (any) -> () }

local UI = "src/client/EldoriaRaceUI.client.luau"

local cases: { Case } = {}
local function add(name: string, run: (any) -> ())
	table.insert(cases, { name = name, run = run })
end

local function has(text: string, needle: string): boolean
	return string.find(text, needle, 1, true) ~= nil
end

add("exactly the four races have a preview", function(ctx)
	local rules = ctx.rules
	assert(#rules.RACES == 4, "four races")
	for _, raceId in { "Human", "Elf", "Dwarf", "Orc" } do
		assert(rules.isRace(raceId), raceId)
	end
	for _, bad in { "human", "Troll", "", 5 } :: { any } do
		assert(not rules.isRace(bad), "not a race: " .. tostring(bad))
	end
	assert(not rules.isRace(nil), "nil")
	assert(rules.FOLDER_NAME ~= "EldoriaPreview", "apart from the outfit sets")
end)

add("expectedCount takes integers from 2 to MAX_PARTS only", function(ctx)
	local count = ctx.rules.expectedCount
	assert(count(2) == 2 and count(16) == 16 and count(ctx.rules.MAX_PARTS) == ctx.rules.MAX_PARTS, "valid")
	for _, bad in { 0, 1, -3, 2.5, ctx.rules.MAX_PARTS + 1, 0 / 0, math.huge, "16", true } :: { any } do
		assert(count(bad) == nil, "invalid: " .. tostring(bad))
	end
	assert(count(nil) == nil, "missing")
end)

add("check: a half-replicated model is never complete", function(ctx)
	local check = ctx.rules.check
	local entries = {
		{ name = "Head", isMeshPart = false },
		{ name = "Skin_Head", isMeshPart = true },
		{ name = "Skin_UpperTorso", isMeshPart = true },
	}
	assert(check(entries, 3), "complete")
	assert(not check(entries, 4) and not check(entries, 2), "another number of parts")
	assert(not check(entries, nil), "the attribute has not arrived")
	assert(not check(nil, 3), "no parts")
	assert(not check({ entries[2], entries[3] }, 2), "no head")
	assert(not check({ entries[1], entries[1], entries[2] }, 3), "two heads")
	assert(not check({ entries[1], { name = "Script", isMeshPart = false } }, 2), "something else")
end)

add("server hook: publisher is started in a pcall and loads no asset itself", function(ctx)
	local server = ctx.read("src/server/EldoriaRaceSystem.server.luau")
	assert(has(server, "require(script.Parent.PreviewFigurePublisher).start()"), "publisher started")
	local at = string.find(server, "PreviewFigurePublisher", 1, true) :: number
	assert(has(string.sub(server, math.max(1, at - 80), at), "pcall"), "inside a pcall")
	local publisher = ctx.read("src/server/PreviewFigurePublisher.luau")
	assert(not has(publisher, "InsertService") and not has(publisher, "loadAsset"), "no second load")
end)

add("client swap: watches the folder, validates, preloads, replaces portrait and figure", function(ctx)
	local ui = ctx.read(UI)
	for _, needle in
		{
			"PreviewFigures.FOLDER_NAME",
			"PreviewFigures.isRace(raceId)",
			"folder.ChildAdded:Connect(consider)",
			"model.ChildAdded:Connect(",
			"PreviewFigures.check(",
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
	local ui = ctx.read(UI)
	-- Rig result after the model: the guard sits before both the success and the failure branch.
	local guard = string.find(ui, "\t\tif modelApplied[raceId] then", 1, true)
	local success = string.find(ui, "templates[raceId] = rig", 1, true)
	local failure = string.find(ui, "failed[raceId] = true", 1, true)
	assert(guard and success and failure, "markers found")
	assert(guard < success and guard < failure, "guard before the rig result is used")
	-- Rig failed before the model: all three failure marks are cleared.
	local apply = string.match(ui, "local function applyPreviewModel(.-)\nend\n")
	assert(apply, "applyPreviewModel found")
	for _, needle in
		{
			"modelApplied[raceId] = true",
			"failed[raceId] = nil",
			'FindFirstChild("RaceIcon")',
			"card.placeholder:Destroy()",
		}
	do
		assert(has(apply, needle), "on swap: " .. needle)
	end
end)

add("client: no appearance, dressing, toy face or clothing hiding for the published models", function(ctx)
	local ui = ctx.read(UI)
	local from = string.find(ui, "-- Published figures:", 1, true) :: number
	local to = string.find(ui, "-- Connections and clean-up", 1, true) :: number
	assert(from and to and from < to, "section found")
	local section = string.sub(ui, from, to)
	for _, forbidden in
		{ "ApplyRaceAppearance", "dressPreview", "addToyFace", "PREVIEW_CLOTHING", "Transparency" }
	do
		assert(not has(section, forbidden), "not in the model section: " .. forbidden)
	end
end)

add("client: the warm-clone refresh runs per race, resolves state at fire time and cleans up", function(ctx)
	local ui = ctx.read(UI)
	local run = string.match(ui, "local function startRefresh%(raceId: string%)(.-)\nend\n")
	assert(run, "startRefresh found")
	assert(not has(run, "startRefresh("), "never called from inside the run")
	for _, needle in
		{
			"stopRefresh(raceId)",
			"templates[raceId]",
			"warm.Parent = workspace",
			"part.CanCollide = false",
			"part.CanTouch = false",
			"part.CanQuery = false",
			"part.CastShadow = false",
			"part.Anchored = true",
			"if shown and gui.Parent then",
			"local figure = figures[raceId]",
			"if figure and figureShown == figure.model then",
			"portrait.Parent == card.portrait",
			"done:Destroy()",
		}
	do
		assert(has(run, needle), "refresh pin: " .. needle)
	end
	assert(has(ui, "local REFRESH_AT = { 2, 6, 15 }"), "refresh times")
	assert(
		has(ui, "task.cancel(thread)") and has(ui, "warm:Destroy() -- a cancelled thread"),
		"cancel and destroy"
	)
	assert(not has(ui, "templates.Human"), "no race is special")
	local setShownBody = string.match(ui, "local function setShown%(.-\nend\n")
	assert(setShownBody, "setShown found")
	assert(
		has(setShownBody, "for raceId in modelApplied do\n\t\t\tstartRefresh(raceId)"),
		"every published race is refreshed on show"
	)
	assert(has(setShownBody, "stopAllRefreshes()"), "stopped on hide")
	local apply = string.match(ui, "local function applyPreviewModel(.-)\nend\n")
	assert(
		apply and has(apply, "if shown then\n\t\tstartRefresh(raceId)"),
		"started when applied while shown"
	)
	local destroying = string.match(ui, "gui%.Destroying:Connect%(function%(%)(.-)\nend%)")
	assert(destroying and has(destroying, "stopAllRefreshes()"), "stopped on destroy")
end)

return cases
