--!strict
--[[
	Eldoria - publishes the finished figures of the race selection screen (ModuleScript, server only).
	start() creates ReplicatedStorage.EldoriaPreviewFigures at once and returns. In the background one thread per race waits
	(bounded) until FigureLibrary has built what a player of that race wears by default, and parents a copy of it
	(FigureLibrary.previewModel) to the folder when it is complete. Nothing is loaded here. A race without a figure only
	warns; the client keeps its generated rig. Replication and the look are UNVERIFIED in Studio.

	  PreviewFigurePublisher.start(deps?) -> folder
	  deps = { rules, library, lookData, parent, spawn, wait, warn }, all of them, in tests
]]

local PreviewFigurePublisher = {}

local POLL = 0.25 -- seconds

local function defaultDeps(): any
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local eldoria = ReplicatedStorage:WaitForChild("Eldoria")
	return {
		rules = require(eldoria:WaitForChild("PreviewFigures")) :: any,
		library = require(script.Parent.FigureLibrary) :: any,
		lookData = require(eldoria:WaitForChild("LookData")) :: any,
		parent = ReplicatedStorage,
		spawn = task.spawn,
		wait = task.wait,
		warn = warn,
	}
end

-- The figure of one race as soon as it is built; nil when nothing more is loading or after SETTLE_TIMEOUT. Yields.
local function awaitModel(raceId: string, deps: any): any
	local library = deps.library
	local choice = deps.lookData.kitChoice(raceId) -- what a player who chose nothing wears; nil: no kit race
	local waited = 0
	while true do
		local model = library.previewModel(raceId, choice)
		if model or library.librarySettled() or waited >= library.SETTLE_TIMEOUT then
			return model
		end
		deps.wait(POLL)
		waited += POLL
	end
end

local function publish(raceId: string, folder: any, deps: any)
	local rules = deps.rules
	local model = awaitModel(raceId, deps)
	assert(model, "no figure is built")
	local entries = {}
	for _, child in model:GetChildren() do
		table.insert(entries, { name = child.Name, isMeshPart = child:IsA("MeshPart") })
	end
	local ok, problem = rules.check(entries, #entries)
	if not ok then
		model:Destroy()
		error(problem)
	end
	model.Name = raceId
	model:SetAttribute(rules.RACE_ATTRIBUTE, raceId)
	model:SetAttribute(rules.COUNT_ATTRIBUTE, #entries)
	local old = folder:FindFirstChild(raceId)
	if old then
		old:Destroy()
	end
	model.Parent = folder -- complete before it is visible
end

function PreviewFigurePublisher.start(overrides: any?): any
	local deps: any = overrides or defaultDeps()
	local rules = deps.rules
	local folder = deps.parent:FindFirstChild(rules.FOLDER_NAME)
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = rules.FOLDER_NAME
		folder.Parent = deps.parent
	end
	for _, raceId in rules.RACES do
		deps.spawn(function()
			local ok, problem = pcall(publish, raceId, folder, deps)
			if not ok then
				deps.warn(`[Eldoria] preview figure {raceId} not published: {problem}`)
			end
		end)
	end
	return folder
end

return PreviewFigurePublisher
