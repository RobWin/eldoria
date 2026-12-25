--!nocheck
-- Eldoria Tools: one Studio window for map-building modules (mountain now; valley, lake, river, plateau, map edge, ... later).
-- The window loads every ModuleScript in modules/ (see core/Registry.luau for the module interface), asks for map input
-- (click a point / a path / an area), shows the module's parameters, generates, and removes the last result again.
-- All logic is in core/Controller.luau (tested in Lune); this script only builds the UI and the Studio services.
-- Install: see docs/ELDORIA-TOOLS.md. Use in a disposable test place first; Terrain generation overwrites voxels in its
-- footprint (undo with Ctrl+Z or "Letzten entfernen").

local ChangeHistoryService = game:GetService("ChangeHistoryService")
local Workspace = game:GetService("Workspace")

local Registry = require(script.core.Registry)
local Controller = require(script.core.Controller)
local TerrainIO = require(script.core.TerrainIO)

local PREVIEW_NAME = "_EldoriaToolsVorschau"

-- Studio services handed to the modules ------------------------------------------------------------------------
local terrain = Workspace.Terrain

local function rootFolder()
	local f = Workspace:FindFirstChild("EldoriaTools")
	if not f then
		f = Instance.new("Folder")
		f.Name = "EldoriaTools"
		f.Parent = Workspace
	end
	return f
end

local services = {
	Terrain = terrain,
	Workspace = Workspace,
	ServerStorage = game:GetService("ServerStorage"),
	AssetService = game:GetService("AssetService"),
	makeRegion = function(x0, y0, z0, x1, y1, z1)
		return Region3.new(Vector3.new(x0, y0, z0), Vector3.new(x1, y1, z1))
	end,
	yield = task.wait,
	ensureSlot = function(slot, materialName, tint)
		if terrain:GetMaterialSlot(slot) == nil then
			terrain:SetMaterialSlot(
				slot,
				Enum.Material[materialName],
				"",
				Color3.fromRGB(tint[1], tint[2], tint[3])
			)
		end
	end,
	folderFor = function(id)
		local root = rootFolder()
		local f = root:FindFirstChild(id)
		if not f then
			f = Instance.new("Folder")
			f.Name = id
			f.Parent = root
		end
		return f
	end,
	history = {
		begin = function(name)
			return ChangeHistoryService:TryBeginRecording(name)
		end,
		finish = function(token, commit)
			if token then
				ChangeHistoryService:FinishRecording(
					token,
					if commit
						then Enum.FinishRecordingOperation.Commit
						else Enum.FinishRecordingOperation.Cancel
				)
			end
		end,
	},
	log = print,
}

-- Modules ---------------------------------------------------------------------------------------------------------
local moduleScripts = {}
for _, child in script.modules:GetChildren() do
	if child:IsA("ModuleScript") then
		table.insert(moduleScripts, child)
	end
end
local modules, problems = Registry.load(moduleScripts, require)
for _, problem in problems do
	warn("[EldoriaTools] Modul übersprungen: " .. problem)
end
-- ground height from the voxels (-64 .. 512 studs), new cache for every generate
services.newSampler = function()
	return TerrainIO.groundSampler(services, -64, 512)
end
local controller = Controller.new(modules, services)

-- Preview markers (points, lines) -------------------------------------------------------------------------------------
local function clearPreview()
	local old = Workspace:FindFirstChild(PREVIEW_NAME)
	if old then
		old:Destroy()
	end
end

local function marker(parent, size, shape, cframe)
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Locked = true
	p.Material = Enum.Material.Neon
	p.Color = Color3.fromRGB(255, 170, 40)
	p.Size = size
	p.Shape = shape
	p.CFrame = cframe
	p.Parent = parent
	return p
end

local function updatePreview()
	clearPreview()
	local input = controller:input()
	if input:count() == 0 then
		return
	end
	local folder = Instance.new("Folder")
	folder.Name = PREVIEW_NAME
	folder.Archivable = false
	folder.Parent = Workspace
	local pts = input.points
	for i, p in pts do
		marker(folder, Vector3.new(8, 8, 8), Enum.PartType.Ball, CFrame.new(p.x, p.y + 4, p.z))
		local nextP = pts[i + 1] or (if input.kind == "area" and #pts > 2 then pts[1] else nil)
		if nextP then
			local a, b = Vector3.new(p.x, p.y + 4, p.z), Vector3.new(nextP.x, nextP.y + 4, nextP.z)
			marker(
				folder,
				Vector3.new(1.5, 1.5, (b - a).Magnitude),
				Enum.PartType.Block,
				CFrame.lookAt((a + b) / 2, b)
			)
		end
	end
end

-- Window ------------------------------------------------------------------------------------------------------------
local toolbar = plugin:CreateToolbar("Eldoria")
local toggleButton =
	toolbar:CreateButton("EldoriaTools", "Eldoria-Werkzeuge: Berg und weitere Module", "", "Werkzeuge")
toggleButton.ClickableWhenViewportHidden = true

local widget = plugin:CreateDockWidgetPluginGui(
	"EldoriaToolsWidget",
	DockWidgetPluginGuiInfo.new(Enum.InitialDockState.Left, false, false, 340, 520, 280, 300)
)
widget.Name = "EldoriaToolsWidget"
widget.Title = "Eldoria Werkzeuge"

local theme = settings().Studio.Theme
local function color(guide, modifier)
	return theme:GetColor(guide, modifier or Enum.StudioStyleGuideModifier.Default)
end

local scroller = Instance.new("ScrollingFrame")
scroller.Name = "Scroller"
scroller.Size = UDim2.fromScale(1, 1)
scroller.BorderSizePixel = 0
scroller.ScrollBarThickness = 8
scroller.AutomaticCanvasSize = Enum.AutomaticSize.Y
scroller.CanvasSize = UDim2.new()
scroller.Parent = widget
local layout = Instance.new("UIListLayout")
layout.Padding = UDim.new(0, 4)
layout.SortOrder = Enum.SortOrder.LayoutOrder
layout.Parent = scroller
local padding = Instance.new("UIPadding")
padding.PaddingLeft, padding.PaddingRight, padding.PaddingTop, padding.PaddingBottom =
	UDim.new(0, 8), UDim.new(0, 8), UDim.new(0, 8), UDim.new(0, 8)
padding.Parent = scroller

local picking = false
local mouse = plugin:GetMouse()
local order = 0

local function nextOrder()
	order += 1
	return order
end

local function label(text, name, height, bold)
	local l = Instance.new("TextLabel")
	l.Name = name or "Label"
	l.BackgroundTransparency = 1
	l.Size = UDim2.new(1, 0, 0, height or 20)
	l.Text = text
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.TextWrapped = true
	l.Font = if bold then Enum.Font.SourceSansBold else Enum.Font.SourceSans
	l.TextSize = 15
	l.TextColor3 = color(Enum.StudioStyleGuideColor.MainText)
	l.LayoutOrder = nextOrder()
	l.Parent = scroller
	return l
end

local function button(text, name, onClick, active, enabled)
	local b = Instance.new("TextButton")
	b.Name = name
	b.Size = UDim2.new(1, 0, 0, 28)
	b.Text = text
	b.Font = Enum.Font.SourceSans
	b.TextSize = 15
	local mod = if enabled == false
		then Enum.StudioStyleGuideModifier.Disabled
		elseif active then Enum.StudioStyleGuideModifier.Selected
		else Enum.StudioStyleGuideModifier.Default
	b.BackgroundColor3 = color(Enum.StudioStyleGuideColor.Button, mod)
	b.TextColor3 = color(Enum.StudioStyleGuideColor.ButtonText, mod)
	b.BorderColor3 = color(Enum.StudioStyleGuideColor.ButtonBorder)
	b.AutoButtonColor = enabled ~= false
	b.LayoutOrder = nextOrder()
	b.Parent = scroller
	b.Activated:Connect(function()
		if enabled ~= false then
			onClick()
		end
	end)
	return b
end

local function setPicking(on)
	picking = on
	if on then
		plugin:Activate(true)
	else
		plugin:Deactivate()
	end
end

local function render()
	for _, c in scroller:GetChildren() do
		if c:IsA("GuiObject") then
			c:Destroy()
		end
	end
	order = 0
	scroller.BackgroundColor3 = color(Enum.StudioStyleGuideColor.MainBackground)
	local current = controller.current
	if current == nil then
		label("Keine Module gefunden.", "NoModules", 24, true)
		for _, p in problems do
			label(p, "Problem", 40)
		end
		return
	end
	label("Werkzeug", "ToolHeader", 20, true)
	for _, def in modules do
		button(def.title, "Module_" .. def.id, function()
			setPicking(false)
			controller:select(def.id)
		end, def == current)
	end
	for _, p in problems do
		label("Übersprungen: " .. p, "Problem", 40)
	end

	label("Einstellungen", "ParamHeader", 22, true)
	local values = controller:params()
	for _, p in current.params do
		local row = Instance.new("Frame")
		row.Name = "Row_" .. p.key
		row.BackgroundTransparency = 1
		row.Size = UDim2.new(1, 0, 0, 26)
		row.LayoutOrder = nextOrder()
		row.Parent = scroller
		local l = Instance.new("TextLabel")
		l.BackgroundTransparency = 1
		l.Size = UDim2.fromScale(0.55, 1)
		l.Text = p.label
		l.TextXAlignment = Enum.TextXAlignment.Left
		l.Font = Enum.Font.SourceSans
		l.TextSize = 15
		l.TextColor3 = color(Enum.StudioStyleGuideColor.MainText)
		l.Parent = row
		if p.type == "number" then
			local box = Instance.new("TextBox")
			box.Name = "Param_" .. p.key
			box.Size = UDim2.fromScale(0.45, 1)
			box.Position = UDim2.fromScale(0.55, 0)
			box.Text = string.format("%g", values[p.key])
			box.ClearTextOnFocus = false
			box.Font = Enum.Font.SourceSans
			box.TextSize = 15
			box.BackgroundColor3 = color(Enum.StudioStyleGuideColor.InputFieldBackground)
			box.TextColor3 = color(Enum.StudioStyleGuideColor.MainText)
			box.BorderColor3 = color(Enum.StudioStyleGuideColor.InputFieldBorder)
			box.Parent = row
			box.FocusLost:Connect(function()
				controller:setParam(p.key, box.Text)
			end)
		else
			local b = Instance.new("TextButton")
			b.Name = "Param_" .. p.key
			b.Size = UDim2.fromScale(0.45, 1)
			b.Position = UDim2.fromScale(0.55, 0)
			b.Font = Enum.Font.SourceSans
			b.TextSize = 15
			b.BackgroundColor3 = color(Enum.StudioStyleGuideColor.Button)
			b.TextColor3 = color(Enum.StudioStyleGuideColor.ButtonText)
			b.BorderColor3 = color(Enum.StudioStyleGuideColor.ButtonBorder)
			if p.type == "boolean" then
				b.Text = if values[p.key] then "Ja" else "Nein"
				b.Activated:Connect(function()
					controller:setParam(p.key, not values[p.key])
				end)
			else
				b.Text = tostring(values[p.key])
				b.Activated:Connect(function()
					local i = table.find(p.options, values[p.key]) or 0
					controller:setParam(p.key, p.options[i % #p.options + 1])
				end)
			end
			b.Parent = row
		end
	end

	local input = controller:input()
	if current.inputs ~= "none" then
		label("Ort auf der Karte", "InputHeader", 22, true)
		label(input:describe(), "InputDescription", 34)
		local verb = ({
			point = "Punkt im Fenster anklicken",
			path = "Pfadpunkte anklicken",
			area = "Ecken der Fläche anklicken",
		})[current.inputs]
		button(if picking then "Auswahl beenden (Esc)" else verb, "PickButton", function()
			setPicking(not picking)
			render()
		end, picking)
		if current.inputs ~= "point" then
			button("Letzten Punkt löschen", "UndoPointButton", function()
				controller:undoPoint()
			end, false, input:count() > 0)
		end
		button("Eingabe zurücksetzen", "ClearButton", function()
			controller:clearInput()
		end, false, input:count() > 0)
	end

	local can, why = controller:canGenerate()
	label("Aktion", "ActionHeader", 22, true)
	button("Erzeugen", "GenerateButton", function()
		setPicking(false)
		controller:generate()
	end, false, can)
	button(("Letzten entfernen (%d)"):format(#controller.stack), "RemoveButton", function()
		controller:removeLast()
	end, false, controller:canRemove())
	local text = controller.status
	if text == "" and not can then
		text = why
	end
	label(text, "StatusLabel", 110)
end

controller:onChange(function()
	updatePreview()
	render()
end)

mouse.Button1Down:Connect(function()
	if not picking then
		return
	end
	local ray = mouse.UnitRay
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { Workspace:FindFirstChild(PREVIEW_NAME) }
	params.IgnoreWater = true
	local hit = Workspace:Raycast(ray.Origin, ray.Direction * 20000, params)
	if hit then
		controller:addPoint({ x = hit.Position.X, y = hit.Position.Y, z = hit.Position.Z })
		if controller.current.inputs == "point" then
			setPicking(false)
			render()
		end
	end
end)

plugin.Deactivation:Connect(function()
	if picking then
		picking = false
		render()
	end
end)

toggleButton.Click:Connect(function()
	widget.Enabled = not widget.Enabled
end)
widget:GetPropertyChangedSignal("Enabled"):Connect(function()
	toggleButton:SetActive(widget.Enabled)
end)
settings().Studio.ThemeChanged:Connect(function()
	theme = settings().Studio.Theme
	render()
end)
plugin.Unloading:Connect(function()
	clearPreview()
end)

render()
print(("[EldoriaTools] %d Modul(e) geladen: %s"):format(
	#modules,
	table.concat(
		(function()
			local ids = {}
			for _, m in modules do
				table.insert(ids, m.id)
			end
			return ids
		end)(),
		", "
	)
))
