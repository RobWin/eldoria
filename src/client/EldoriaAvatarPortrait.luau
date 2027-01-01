--[[
	Eldoria – avatar portrait: a live picture of the LOCAL player's own character next to the inventory
	grid and the loot window, so the owner sees their avatar (and its worn armor) while looting.

	ModuleScript. It creates NO ScreenGui: EldoriaInventoryGrid passes its existing "EldoriaUI" gui and the
	loaded UiKit, then calls setTarget (ONE atomic setter: docked into a host frame of the character window, or standalone at
	a rect from the pure UiLayout.portraitRect, or nil to hide) and setActive (grid or loot window visible).
	Switching between docked and standalone only reparents the existing ViewportFrame and placeholder (the
	camera stays with the viewport); the clone is not rebuilt. Docked, the viewport is transparent so the figure
	backdrop shows and the standalone panel frame stays hidden. No remote, no server contact, no protocol: presentation
	only, players stay R15, no assets and no 3D models are used.

	The picture is a sanitised CLONE of the character in one ViewportFrame (the clone is parented directly to it). The clone
	exists only while the portrait is active AND placed (docked or a rect); hiding or destroying removes it. It is rebuilt,
	debounced (task.delay plus a cancel token), when CharacterAppearanceLoaded fires, a character attribute
	RaceId / EldoriaCustomBody / EldoriaVisualStatus / EldoriaAppearanceRev changes, the server replaces
	the "EldoriaArmor" folder in the character (removed, then added) or a new character spawns. There is no
	per-frame work. Per-character connections are dropped on CharacterRemoving and in destroy().
	A failed clone shows the visible text "Preview unavailable", a character whose appearance is not loaded
	yet shows "Loading..." (rebuilt on CharacterAppearanceLoaded), never nothing.

	Known debt: the sanitising (sanitisedClone) is a copy of the one in EldoriaCharacterSheet. Extract one
	shared helper later; a test keeps the two class lists equal until then.

	Studio rendering is UNVERIFIED.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LOAD_TIMEOUT = 10

local sharedFolder = ReplicatedStorage:WaitForChild("Eldoria", LOAD_TIMEOUT)
if not sharedFolder then
	error("[AvatarPortrait] ReplicatedStorage.Eldoria not found.")
end

local function loadShared(name)
	local module = sharedFolder:WaitForChild(name, LOAD_TIMEOUT)
	if not module then
		error("[AvatarPortrait] shared module " .. name .. " not found within " .. LOAD_TIMEOUT .. "s.")
	end
	return require(module)
end

local UiLayout = loadShared("UiLayout")
local UiTheme = loadShared("UiTheme")

local palette = UiTheme.palette
local REBUILD_DELAY = 0.3
local FIELD_OF_VIEW = 35
local PORTRAIT_Z = 3 -- well below the loot drag ghost (ZIndex 100)
local INSET = 4
local UNAVAILABLE_TEXT = "Preview unavailable"
local LOADING_TEXT = "Loading..."
local ARMOR_FOLDER = "EldoriaArmor"
local WATCHED_ATTRIBUTES = { "RaceId", "EldoriaCustomBody", "EldoriaVisualStatus", "EldoriaAppearanceRev" }
-- Same classes as sanitisedClone in EldoriaCharacterSheet (kept equal by a test).
local SANITISE_CLASSES = { "LuaSourceContainer", "Tool", "Animator", "ForceField", "BillboardGui", "Sound" }

local Portrait = {}

local function rgb(values)
	return Color3.fromRGB(values[1], values[2], values[3])
end

-- Move visual parts out of the already detached character clone before its Tools are destroyed.
-- Keep the pose/grip CFrames, meshes and material data. No Tool, joint, script or interaction survives.
local function keepHeldVisual(clone)
	local tool = clone:FindFirstChildOfClass("Tool")
	if not tool or type(tool:GetAttribute("ItemId")) ~= "string" then
		return
	end
	local holder = Instance.new("Folder")
	holder.Name = "HeldPreviewVisual"
	for _, part in ipairs(tool:GetDescendants()) do
		if part:IsA("BasePart") then
			part.Parent = holder
		end
	end
	for _, part in ipairs(holder:GetChildren()) do
		for _, surface in ipairs(part:GetChildren()) do
			if
				surface:IsA("DataModelMesh")
				or surface:IsA("Decal")
				or surface:IsA("Texture")
				or surface:IsA("SurfaceAppearance")
			then
				surface:ClearAllChildren()
			else
				surface:Destroy()
			end
		end
		part.CanCollide = false
		part.CanTouch = false
		part.CanQuery = false
	end
	holder.Parent = clone
end

-- Clone of the character that is safe to show in a ViewportFrame, or nil if cloning is not possible.
local function sanitisedClone(character, includeHeldVisual)
	local clone = nil
	local wasArchivable = character.Archivable
	pcall(function()
		character.Archivable = true
		clone = character:Clone()
	end)
	pcall(function()
		character.Archivable = wasArchivable
	end)
	if not clone then
		return nil
	end
	if includeHeldVisual and not pcall(keepHeldVisual, clone) then
		clone:Destroy()
		return nil
	end
	local doomed = {}
	for _, descendant in ipairs(clone:GetDescendants()) do
		for _, className in ipairs(SANITISE_CLASSES) do
			if descendant:IsA(className) then
				table.insert(doomed, descendant)
				break
			end
		end
	end
	for _, item in ipairs(doomed) do
		item:Destroy()
	end
	for _, descendant in ipairs(clone:GetDescendants()) do
		if descendant:IsA("BasePart") then
			descendant.Anchored = true
		end
	end
	return clone
end

-- options: gui (the existing ScreenGui), kit (UiKit).
-- Returns { setTarget(target | nil), setActive(boolean), destroy() }; see setTarget.
function Portrait.init(options)
	local gui = options.gui
	local unavailableText = options.unavailableText or UNAVAILABLE_TEXT
	local loadingText = options.loadingText or LOADING_TEXT
	local synchronizingText = options.synchronizingText or loadingText
	local kit = options.kit
	local player = Players.LocalPlayer

	local active = false
	local rect = nil
	local dockHost = nil -- docked: the host Frame inside the character window's figure area
	local dockW, dockH = 0, 0 -- docked: figure size from the layout (not AbsoluteSize)
	local wanted = false
	local destroyed = false
	local rebuildToken = 0
	local connections = {} -- init-time: CharacterAdded, CharacterRemoving, CharacterAppearanceLoaded
	local charConnections = {} -- per character, only while wanted
	local boxSize = nil
	local boxCentre = nil
	local camera = nil

	local frame = kit.panel({
		parent = gui,
		name = "AvatarPortrait",
		size = UDim2.fromOffset(150, 250),
		position = UDim2.fromOffset(0, 0),
		visible = false,
		zIndex = PORTRAIT_Z,
	})
	frame.Active = false -- never takes input; the loot drop area and the grid stay reachable

	local viewport = Instance.new("ViewportFrame")
	viewport.Name = "Preview"
	viewport.Active = false
	viewport.Position = UDim2.fromOffset(INSET, INSET)
	viewport.Size = UDim2.new(1, -2 * INSET, 1, -2 * INSET)
	viewport.BackgroundColor3 = rgb(palette.backgroundDeep)
	viewport.BorderSizePixel = 0
	viewport.Ambient = rgb(palette.textDim)
	viewport.LightColor = rgb(palette.text)
	viewport.ZIndex = PORTRAIT_Z + 2
	viewport.Parent = frame
	local viewportCorner = Instance.new("UICorner")
	viewportCorner.CornerRadius = UDim.new(0, 6)
	viewportCorner.Parent = viewport

	local placeholder = Instance.new("TextLabel")
	placeholder.Name = "PreviewPlaceholder"
	placeholder.Active = false
	placeholder.BackgroundTransparency = 1
	placeholder.BorderSizePixel = 0
	placeholder.Font = Enum.Font.Gotham
	placeholder.TextSize = 13
	placeholder.TextColor3 = rgb(palette.textDim)
	placeholder.TextWrapped = true
	placeholder.TextXAlignment = Enum.TextXAlignment.Center
	placeholder.Text = unavailableText
	placeholder.Size = UDim2.new(1, -2 * INSET, 0, 40)
	placeholder.Position = UDim2.fromOffset(INSET, 20)
	placeholder.ZIndex = PORTRAIT_Z + 3
	placeholder.Visible = false
	placeholder.Parent = frame

	local function clearClone()
		for _, child in ipairs(viewport:GetChildren()) do
			if not child:IsA("UICorner") then
				child:Destroy()
			end
		end
		viewport.CurrentCamera = nil
		boxSize = nil
		boxCentre = nil
		camera = nil
	end

	-- Camera in front of the character (it looks toward -Z), distance from the box and the frame aspect.
	local function frameCamera()
		if not (camera and boxSize and boxCentre) then
			return
		end
		local aspect = 0.6
		if dockHost then
			if dockW > 0 and dockH > 0 then
				aspect = dockW / dockH
			end
		elseif rect and rect.h > 0 and rect.w > 0 then
			aspect = rect.w / rect.h
		end
		local distance = UiLayout.viewportCameraDistance(boxSize.X / aspect, boxSize.Y, camera.FieldOfView)
		camera.CFrame = CFrame.lookAt(boxCentre + Vector3.new(0, 0, -distance), boxCentre)
	end

	local function buildUnsafe()
		if options.canRefresh and not options.canRefresh() then
			return
		end
		clearClone()
		local character = player and player.Character
		-- A half-loaded character (no appearance yet) is not cloned: show a text and wait for
		-- CharacterAppearanceLoaded, which already schedules a rebuild.
		if options.appearanceReady and not options.appearanceReady(character) then
			placeholder.Text = synchronizingText
			placeholder.Visible = true
			return
		end
		local appearanceLoaded = true -- if the call itself fails, treat the appearance as loaded
		if player and character then
			local okCall, loaded = pcall(function()
				return player:HasAppearanceLoaded()
			end)
			if okCall and loaded == false then
				appearanceLoaded = false
			end
		end
		if not appearanceLoaded then
			placeholder.Text = loadingText
			placeholder.Visible = true
			return
		end
		placeholder.Text = unavailableText
		local clone = character and sanitisedClone(character, options.includeHeldVisual) or nil
		placeholder.Visible = clone == nil
		if not clone then
			return
		end
		local ok = pcall(function()
			clone:PivotTo(CFrame.new(0, 0, 0))
			local boxCFrame, size = clone:GetBoundingBox()
			clone.Parent = viewport
			local cam = Instance.new("Camera")
			cam.FieldOfView = FIELD_OF_VIEW
			cam.Parent = viewport
			viewport.CurrentCamera = cam
			camera = cam
			boxSize = size
			boxCentre = boxCFrame.Position
			frameCamera()
		end)
		if not ok then
			clone:Destroy()
			clearClone()
			placeholder.Text = unavailableText
			placeholder.Visible = true
		end
	end

	-- Never throws: any error shows the placeholder instead of reaching the grid or loot handlers.
	local function build()
		if not pcall(buildUnsafe) then
			pcall(clearClone)
			placeholder.Text = unavailableText
			placeholder.Visible = true
		end
	end

	local function cancelRebuild()
		rebuildToken += 1
	end

	local function scheduleRebuild()
		if not wanted then
			return
		end
		rebuildToken += 1
		local token = rebuildToken
		task.delay(REBUILD_DELAY, function()
			if wanted and not destroyed and token == rebuildToken then
				build()
			end
		end)
	end

	local function unhookCharacter()
		for _, connection in ipairs(charConnections) do
			connection:Disconnect()
		end
		charConnections = {}
	end

	local function hookCharacter(character)
		unhookCharacter()
		for _, attribute in ipairs(WATCHED_ATTRIBUTES) do
			table.insert(
				charConnections,
				character:GetAttributeChangedSignal(attribute):Connect(scheduleRebuild)
			)
		end
		-- The server replaces the armor folder: Remove, then Add. Both only schedule one debounced rebuild.
		table.insert(
			charConnections,
			character.ChildAdded:Connect(function(child)
				if
					child.Name == ARMOR_FOLDER and child:IsA("Folder")
					or (options.includeHeldVisual and child:IsA("Tool"))
				then
					scheduleRebuild()
				end
			end)
		)
		table.insert(
			charConnections,
			character.ChildRemoved:Connect(function(child)
				if child.Name == ARMOR_FOLDER or (options.includeHeldVisual and child:IsA("Tool")) then
					scheduleRebuild()
				end
			end)
		)
	end

	-- Applies the combined state: the clone and the character hooks exist only while active AND placed.
	local function refreshUnsafe()
		if destroyed then
			return
		end
		local nowWanted = active and (dockHost ~= nil or rect ~= nil)
		-- Placement first, BEFORE the unchanged-state return: a switch between docked and standalone while
		-- wanted stays true (loot opening over a docked portrait) must still reparent.
		if dockHost then
			if viewport.Parent ~= dockHost then
				viewport.Parent = dockHost
				placeholder.Parent = dockHost
			end
			viewport.Position = UDim2.fromOffset(0, 0)
			viewport.Size = UDim2.fromScale(1, 1)
			viewport.BackgroundTransparency = 1
			frame.Visible = false
		else
			if viewport.Parent ~= frame then
				viewport.Parent = frame
				placeholder.Parent = frame
			end
			viewport.Position = UDim2.fromOffset(INSET, INSET)
			viewport.Size = UDim2.new(1, -2 * INSET, 1, -2 * INSET)
			viewport.BackgroundTransparency = 0
			if rect then
				frame.Position = UDim2.fromOffset(rect.x, rect.y)
				frame.Size = UDim2.fromOffset(rect.w, rect.h)
			end
			frame.Visible = nowWanted
		end
		viewport.Visible = nowWanted
		if nowWanted == wanted then
			if nowWanted then
				frameCamera()
			end
			return
		end
		wanted = nowWanted
		if wanted then
			local character = player and player.Character
			if character then
				hookCharacter(character)
			end
			build()
		else
			cancelRebuild()
			unhookCharacter()
			clearClone()
			placeholder.Visible = false
		end
	end

	local function refresh()
		if not pcall(refreshUnsafe) then
			placeholder.Text = unavailableText
			placeholder.Visible = active and (dockHost ~= nil or rect ~= nil) -- docked: frame is hidden
		end
	end

	if player then
		table.insert(
			connections,
			player.CharacterAppearanceLoaded:Connect(function()
				scheduleRebuild() -- a portrait opened early must not stay bare
			end)
		)
		table.insert(
			connections,
			player.CharacterAdded:Connect(function(character)
				if wanted then
					hookCharacter(character)
					scheduleRebuild()
				end
			end)
		)
		table.insert(
			connections,
			player.CharacterRemoving:Connect(function()
				cancelRebuild()
				unhookCharacter()
				if wanted then
					clearClone()
					placeholder.Visible = true
				end
			end)
		)
	end

	local controller = {}

	-- The ONE placement setter. target = { host = Frame, w = number, h = number } docks into the host (figure
	-- size from the layout), target = { rect = { x, y, w, h } } is standalone in gui pixels, anything else hides.
	function controller.setTarget(target)
		local function positive(v)
			return type(v) == "number" and v == v and v > 0 and v < math.huge
		end
		local newHost, newRect = nil, nil
		if type(target) == "table" then
			local host = target.host
			local r = target.rect
			if
				typeof(host) == "Instance"
				and host:IsA("GuiObject")
				and positive(target.w)
				and positive(target.h)
			then
				newHost = host
				dockW, dockH = target.w, target.h
			elseif
				type(r) == "table"
				and type(r.x) == "number"
				and r.x == r.x
				and type(r.y) == "number"
				and r.y == r.y
				and positive(r.w)
				and positive(r.h)
			then
				newRect = { x = r.x, y = r.y, w = r.w, h = r.h }
			end
		end
		dockHost = newHost
		rect = newRect
		refresh()
	end

	function controller.refreshGear(immediate)
		if immediate and wanted and not destroyed then
			cancelRebuild()
			build()
		else
			scheduleRebuild()
		end
	end

	function controller.setActive(value)
		active = value == true
		refresh()
	end

	function controller.destroy()
		if destroyed then
			return
		end
		destroyed = true
		wanted = false
		cancelRebuild()
		for _, connection in ipairs(connections) do
			connection:Disconnect()
		end
		connections = {}
		unhookCharacter()
		clearClone()
		-- wherever they are parented (a docked host may already be gone), destroy them explicitly
		viewport:Destroy()
		placeholder:Destroy()
		frame:Destroy()
	end

	return controller
end

return Portrait
