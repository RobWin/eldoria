--[[
	Eldoria – FX kit (client composition root)
	Fire, smoke, waterfalls, rivers, lava and the optional underwater look. Presentation only: nothing here
	damages, blocks or saves anything, and every effect part is non-collidable.

	Discovery is only through the CollectionService tag "EldoriaFx" (GetTagged plus added/removed signals, so
	streaming works). A marker is a BasePart or an Attachment whose name starts with FireAnchor_, SmokeAnchor_,
	WaterfallAnchor_, RiverAnchor_, LavaAnchor_ or LavaFallAnchor_. One shared 4 Hz loop picks the nearest markers
	inside the per-category budget; effect instances exist only for picked markers and live under one local folder.
	Without markers nothing is created and nothing runs per frame. See docs/FX-KIT.md.
]]

local CollectionService = game:GetService("CollectionService")
local ContentProvider = game:GetService("ContentProvider")
local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local FxDefs = require(Eldoria:WaitForChild("FxDefs"))
local FxLogic = require(Eldoria:WaitForChild("FxLogic"))
local PlaceConfig = require(Eldoria:WaitForChild("PlaceConfig"))
local UnderwaterState = require(script.Parent:WaitForChild("UnderwaterState"))
local FxFolder = script.Parent:WaitForChild("Fx")
local FireSmoke = require(FxFolder:WaitForChild("FireSmoke"))
local FlowSheet = require(FxFolder:WaitForChild("FlowSheet"))
local Underwater = require(FxFolder:WaitForChild("Underwater"))

local problems = FxDefs.validate()
if #problems > 0 then
	warn("[Eldoria] FX definitions invalid, FX kit not started: " .. problems[1])
	return
end

local realm = FxDefs.resolveRealm(PlaceConfig.realmOf(game.PlaceId))
local DEFAULT_EXTENT = Vector3.new(8, 8, 16) -- width, height/thickness, length of an Attachment marker

type Marker = {
	instance: Instance,
	key: string,
	category: string,
	size: string,
	handle: any?,
	look: string?,
}

local markers: { [Instance]: Marker } = {}
local markerByKey: { [string]: Marker } = {}
local markerCount = 0
local nextId = 0
local selected: { [string]: boolean } = {}
local folder: Folder? = nil
local activeCount = 0
local lighted: { [any]: boolean } = {}
local lightedCount = 0
local flickerConnection: RBXScriptConnection? = nil
local loopThread: thread? = nil
local warnedNames: { [string]: boolean } = {}
local connections: { RBXScriptConnection } = {}
local running = true
local preloadState = "pending" -- pending | ok | failed (store fire textures)
local preloadStarted = false
local preloadThread: thread? = nil
local fireSeen = false

local function fireLook(): string
	return FxLogic.fireLook(preloadState, workspace:GetAttribute(FxDefs.ATTR_STORE_FIRE))
end

local function isReduced(): boolean
	local ok, value = pcall(function()
		return GuiService.ReducedMotionEnabled
	end)
	return ok and value == true
end

local function worldCFrame(instance: Instance): CFrame?
	if instance:IsA("BasePart") then
		return instance.CFrame
	elseif instance:IsA("Attachment") then
		return instance.WorldCFrame
	end
	return nil
end

local function extentOf(instance: Instance): Vector3
	if instance:IsA("BasePart") then
		return instance.Size
	end
	return DEFAULT_EXTENT
end

local function inWorld(instance: Instance): boolean
	return instance:IsDescendantOf(workspace)
end

local function setFlicker()
	local reduced = isReduced()
	if lightedCount > 0 and not reduced then
		if flickerConnection == nil then
			flickerConnection = RunService.Heartbeat:Connect(function()
				local now = os.clock()
				for handle in pairs(lighted) do
					local light = handle.light
					if light ~= nil then
						light.Brightness = handle.lightBase
							* FxLogic.flicker(now, handle.seed, handle.lightAmplitude)
					end
				end
			end)
		end
	elseif flickerConnection ~= nil then
		flickerConnection:Disconnect()
		flickerConnection = nil
		for handle in pairs(lighted) do
			if handle.light ~= nil then
				handle.light.Brightness = handle.lightBase
			end
		end
	end
end

local function destroyEffect(marker: Marker)
	local handle = marker.handle
	if handle == nil then
		return
	end
	marker.handle = nil
	if lighted[handle] then
		lighted[handle] = nil
		lightedCount -= 1
	end
	activeCount -= 1
	pcall(handle.destroy)
	if activeCount <= 0 and folder ~= nil then
		folder:Destroy()
		folder = nil
	end
	setFlicker()
end

local function createEffect(marker: Marker)
	local instance = marker.instance
	local cframe = worldCFrame(instance)
	if marker.handle ~= nil or cframe == nil or not inWorld(instance) then
		return
	end
	if folder == nil then
		local created = Instance.new("Folder")
		created.Name = FxDefs.FOLDER_NAME
		created.Parent = workspace
		folder = created
	end
	local reduced = isReduced()
	local ctx = {
		folder = folder,
		defs = FxDefs,
		logic = FxLogic,
		realm = realm,
		rateScale = if reduced then FxDefs.reducedMotion.rateScale else 1,
		flowScale = if reduced then FxDefs.reducedMotion.flowScale else 1,
	}
	local info = {
		key = marker.key,
		category = marker.category,
		size = marker.size,
		cframe = cframe,
		extent = extentOf(instance),
		look = if marker.category == "Fire" then fireLook() else nil,
	}
	local factory = if marker.category == "Fire" or marker.category == "Smoke"
		then FireSmoke.create
		else FlowSheet.create
	local ok, result = pcall(factory, ctx, info)
	if not ok then
		warn("[Eldoria] FX effect failed for " .. marker.key .. ": " .. tostring(result))
		local leftover = folder and folder:FindFirstChild("Fx_" .. marker.key)
		if leftover ~= nil then
			leftover:Destroy()
		end
		if activeCount <= 0 and folder ~= nil then
			folder:Destroy()
			folder = nil
		end
		return
	end
	marker.handle = result
	marker.look = info.look
	activeCount += 1
	if result.light ~= nil then
		lighted[result] = true
		lightedCount += 1
	end
	setFlicker()
end

local function destroyAll()
	for _, marker in pairs(markers) do
		destroyEffect(marker)
	end
	selected = {}
end

local function tick()
	local camera = workspace.CurrentCamera
	if camera == nil then
		return
	end
	local origin = camera.CFrame.Position
	local candidates = {}
	for instance, marker in pairs(markers) do
		local cframe = worldCFrame(instance)
		if cframe ~= nil and inWorld(instance) then
			local position = cframe.Position
			table.insert(candidates, {
				key = marker.key,
				category = marker.category,
				x = position.X,
				y = position.Y,
				z = position.Z,
				maxDistance = FxDefs.maxDistance(marker.category, marker.size),
			})
		end
	end
	local nextSelected, added, removed =
		FxLogic.select(candidates, { x = origin.X, y = origin.Y, z = origin.Z }, selected, FxDefs.budgets)
	selected = nextSelected
	for _, key in ipairs(removed) do
		local marker = markerByKey[key]
		if marker ~= nil then
			destroyEffect(marker)
		end
	end
	for _, key in ipairs(added) do
		local marker = markerByKey[key]
		if marker ~= nil then
			createEffect(marker)
		end
	end
end

-- The fire look changed (attribute or preload result): rebuild the active Fire effects; tick() recreates them
-- because their keys leave `selected` here.
local function refreshFire()
	local look = fireLook()
	local changed = false
	for _, marker in pairs(markers) do
		if marker.category == "Fire" and marker.handle ~= nil and marker.look ~= look then
			destroyEffect(marker)
			selected[marker.key] = nil
			changed = true
		end
	end
	if changed and running and markerCount > 0 then
		pcall(tick)
	end
end

local preloadEmitters: { Instance } = {}

local function destroyPreloadEmitters()
	local list = preloadEmitters
	preloadEmitters = {}
	for _, emitter in ipairs(list) do
		emitter:Destroy()
	end
end

-- One non-blocking preload of the store fire textures, started by the first Fire marker.
local function ensurePreload()
	if preloadStarted or not fireSeen or not running then
		return
	end
	if workspace:GetAttribute(FxDefs.ATTR_STORE_FIRE) == false then
		return
	end
	preloadStarted = true
	preloadThread = task.spawn(function()
		local ids: { string } = {}
		for _, key in ipairs(FxDefs.storeTextureKeys) do
			table.insert(ids, FxDefs.textures[key])
		end
		-- PreloadAsync reports Failure for id strings; it needs instances with the content set.
		for _, id in ipairs(ids) do
			local emitter = Instance.new("ParticleEmitter")
			emitter.Texture = id
			table.insert(preloadEmitters, emitter)
		end
		local statuses: { [string]: string } = {}
		local callOk = pcall(function()
			ContentProvider:PreloadAsync(
				preloadEmitters,
				function(contentId: string, status: Enum.AssetFetchStatus)
					statuses[contentId] = status.Name
				end
			)
		end)
		destroyPreloadEmitters()
		preloadThread = nil
		if not running then
			return
		end
		preloadState = FxLogic.preloadResult(callOk, ids, statuses)
		refreshFire()
	end)
end

local function startLoop()
	if loopThread ~= nil or not running then
		return
	end
	loopThread = task.spawn(function()
		while running and markerCount > 0 do
			local ok, err = pcall(tick)
			if not ok then
				warn("[Eldoria] FX selection failed: " .. tostring(err))
			end
			task.wait(1 / FxDefs.selectionHz)
		end
		loopThread = nil
	end)
end

local function register(instance: Instance)
	if markers[instance] ~= nil or not (instance:IsA("BasePart") or instance:IsA("Attachment")) then
		return
	end
	local parsed = FxLogic.parseMarker(instance.Name, instance:GetAttribute(FxDefs.ATTR_SIZE))
	if parsed == nil then
		if not warnedNames[instance.Name] then
			warnedNames[instance.Name] = true
			warn(
				"[Eldoria] FX tag on "
					.. instance.Name
					.. " ignored: name does not start with a known anchor prefix"
			)
		end
		return
	end
	nextId += 1
	local marker: Marker = {
		instance = instance,
		key = string.format("%s#%06d", instance.Name, nextId),
		category = parsed.category,
		size = parsed.size,
		handle = nil,
	}
	markers[instance] = marker
	markerByKey[marker.key] = marker
	markerCount += 1
	if marker.category == "Fire" then
		fireSeen = true
		ensurePreload()
	end
	startLoop()
end

local function unregister(instance: Instance)
	local marker = markers[instance]
	if marker == nil then
		return
	end
	destroyEffect(marker)
	selected[marker.key] = nil
	markerByKey[marker.key] = nil
	markers[instance] = nil
	markerCount -= 1
	-- The loop thread ends by itself once markerCount reaches 0.
end

table.insert(connections, CollectionService:GetInstanceAddedSignal(FxDefs.TAG):Connect(register))
table.insert(connections, CollectionService:GetInstanceRemovedSignal(FxDefs.TAG):Connect(unregister))
for _, instance in ipairs(CollectionService:GetTagged(FxDefs.TAG)) do
	register(instance)
end

-- Reduced motion changes rates, flow speed and flicker: rebuild what exists, the next tick recreates it.
local okSignal, reducedSignal = pcall(function()
	return GuiService:GetPropertyChangedSignal("ReducedMotionEnabled")
end)
if okSignal then
	table.insert(
		connections,
		reducedSignal:Connect(function()
			destroyAll()
			setFlicker()
			if markerCount > 0 then
				pcall(tick)
			end
		end)
	)
end

-- Store fire switch: unset or true = on, false = built-in sprites. Turning it on starts the preload if needed.
table.insert(
	connections,
	workspace:GetAttributeChangedSignal(FxDefs.ATTR_STORE_FIRE):Connect(function()
		ensurePreload()
		refreshFire()
	end)
)

-- Off by default: the module only watches the workspace attribute EldoriaFxUnderwater.
local underwater = Underwater.start({
	defs = FxDefs,
	logic = FxLogic,
	state = UnderwaterState,
	realm = realm,
	reducedMotion = isReduced,
})

script.Destroying:Once(function()
	running = false
	for _, connection in ipairs(connections) do
		connection:Disconnect()
	end
	connections = {}
	if loopThread ~= nil then
		pcall(task.cancel, loopThread)
		loopThread = nil
	end
	if preloadThread ~= nil then
		pcall(task.cancel, preloadThread)
		preloadThread = nil
	end
	destroyPreloadEmitters()
	destroyAll()
	if flickerConnection ~= nil then
		flickerConnection:Disconnect()
		flickerConnection = nil
	end
	underwater.stop()
end)
