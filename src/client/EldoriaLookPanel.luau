--[[
	Eldoria – look panel (issue #338 slice 1), opened from the "Look" button of the character sheet.

	ModuleScript. It creates no ScreenGui and owns no remote: EldoriaClient passes its gui, the UiKit and an
	onSelect(raceId, slot, optionId) callback. Presentation only: the marked option comes from the player
	attributes the server publishes, never from a click here. Closes together with the sheet.
	A character that wears a figure or kit (attribute EldoriaFigure) shows only the slots of LookData.ON_FIGURE, else
	only the other slots; Elf, Dwarf and Orc have only the slot figure there. A slot shows the options of the chosen
	body only and disappears when it has none (LookData optionsFor: a woman has no beard). The rows scroll when they
	are taller than the screen.

	Studio rendering is UNVERIFIED.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria", 10)
local Loc = require(Eldoria:WaitForChild("Loc", 10))
local LookData = require(Eldoria:WaitForChild("LookData", 10))
local UiTheme = require(Eldoria:WaitForChild("UiTheme", 10))

local EldoriaInput = require(script.Parent:WaitForChild("EldoriaInput", 10))

local palette = UiTheme.palette
local BUTTON_WIDTH, BUTTON_HEIGHT, GAP, MARGIN = 140, 28, 6, 10 -- wide enough for the longest figure name on one line
local COLUMNS = 3
local WIDTH = COLUMNS * BUTTON_WIDTH + (COLUMNS - 1) * GAP + 2 * MARGIN + 12
local ROW_HEIGHT = 20 + BUTTON_HEIGHT + 10
local WRAP_HEIGHT = BUTTON_HEIGHT + GAP
local TITLE_HEIGHT = 44

local LookPanel = {}

local function rgb(values)
	return Color3.fromRGB(values[1], values[2], values[3])
end

local function corner(parent)
	local object = Instance.new("UICorner")
	object.CornerRadius = UDim.new(0, 5)
	object.Parent = parent
end

-- options: gui, kit (UiKit), onSelect(raceId, slot, optionId). Returns { toggle(sheetFrame) }.
function LookPanel.init(options)
	local gui, kit, onSelect = options.gui, options.kit, options.onSelect
	local player = Players.LocalPlayer
	local locale = player.LocaleId

	local panel, content = kit.panel({
		parent = gui,
		name = "LookPanel",
		title = Loc.format("look.title", nil, locale),
		visible = false,
		size = UDim2.fromOffset(WIDTH, TITLE_HEIGHT + 3 * ROW_HEIGHT),
		zIndex = 15,
	})
	CollectionService:AddTag(panel, "EldoriaCursorPanel") -- frees the mouse cursor while open (EldoriaMovement)

	local close = Instance.new("TextButton")
	close.Name = "Close"
	close.AnchorPoint = Vector2.new(1, 0)
	close.Position = UDim2.new(1, -4, 0, 2)
	close.Size = UDim2.fromOffset(24, 24)
	close.BackgroundColor3 = rgb(palette.danger)
	close.Text = "X"
	close.TextColor3 = rgb(palette.text)
	close.Font = Enum.Font.GothamBold
	close.TextSize = 13
	close.ZIndex = 20
	close.Parent = panel
	corner(close)

	local rows = Instance.new("ScrollingFrame")
	rows.Name = "Rows"
	rows.BackgroundTransparency = 1
	rows.BorderSizePixel = 0
	rows.ScrollBarThickness = 6
	rows.ScrollingDirection = Enum.ScrollingDirection.Y
	rows.Size = UDim2.fromScale(1, 1)
	rows.ZIndex = 16
	rows.Parent = content

	local connections = {}
	local watched = nil -- the sheet frame while open

	local function currentRace()
		local character = player.Character
		local raceId = character and character:GetAttribute("RaceId")
		return if type(raceId) == "string" and LookData.RACES[raceId] then raceId else nil
	end

	-- What the server holds for every slot.
	local function published()
		local chosen = {}
		for _, slot in LookData.SLOTS do
			chosen[slot] = player:GetAttribute(LookData.ATTRIBUTES[slot])
		end
		return chosen
	end

	-- Unchosen, or chosen for the other body, means the first option, except a hair colour the game rolled at random.
	local function isCurrent(raceId, slot, option, chosen)
		if slot == "figure" then
			return LookData.showsFigure(
				raceId,
				option,
				player.Character:GetAttribute("EldoriaFigure"),
				chosen
			)
		end
		if chosen[slot] == nil and option.procedural then
			return false
		end
		return option == LookData.current(raceId, slot, chosen)
	end

	local function render()
		for _, child in rows:GetChildren() do
			child:Destroy()
		end
		local raceId = currentRace()
		if not raceId then
			return 0
		end
		local figure = player.Character:GetAttribute("EldoriaFigure") ~= nil
		local chosen = published()
		local body = LookData.body(raceId, chosen)
		local height = 0
		for _, slot in LookData.SLOTS do
			local entries = LookData.optionsFor(raceId, slot, body)
			if #entries == 0 or (LookData.ON_FIGURE[slot] == true) ~= figure then
				continue
			end
			local y = 6 + height
			height += ROW_HEIGHT + (math.ceil(#entries / COLUMNS) - 1) * WRAP_HEIGHT
			local label = Instance.new("TextLabel")
			label.Name = slot
			label.BackgroundTransparency = 1
			label.Position = UDim2.fromOffset(MARGIN, y)
			label.Size = UDim2.new(1, -2 * MARGIN, 0, 18)
			label.Font = Enum.Font.GothamBold
			label.TextSize = 13
			label.TextColor3 = rgb(palette.accent)
			label.TextXAlignment = Enum.TextXAlignment.Left
			label.Text = Loc.format("look.slot." .. slot, nil, locale)
			label.ZIndex = 17
			label.Parent = rows
			for index, option in entries do
				local current = isCurrent(raceId, slot, option, chosen)
				local button = Instance.new("TextButton")
				button.Name = slot .. "_" .. option.id
				local column, row = (index - 1) % COLUMNS, (index - 1) // COLUMNS
				button.Position =
					UDim2.fromOffset(MARGIN + column * (BUTTON_WIDTH + GAP), y + 20 + row * WRAP_HEIGHT)
				button.Size = UDim2.fromOffset(BUTTON_WIDTH, BUTTON_HEIGHT)
				button.BackgroundColor3 = if current
					then Color3.fromRGB(90, 130, 80)
					else rgb(palette.borderDark)
				button.TextColor3 = rgb(palette.text)
				button.Font = Enum.Font.GothamMedium
				button.TextSize = 12
				button.TextWrapped = true
				button.Text = Loc.format(option.locKey, nil, locale)
				button.ZIndex = 17
				button.Parent = rows
				corner(button)
				button.MouseButton1Click:Connect(function()
					onSelect(raceId, slot, option.id)
				end)
			end
		end
		rows.CanvasSize = UDim2.fromOffset(0, height + 6)
		return height
	end

	local function hide()
		for _, connection in connections do
			connection:Disconnect()
		end
		table.clear(connections)
		watched = nil
		panel.Visible = false
	end

	-- Right of the sheet, else left of it, always inside the screen.
	local function place(sheet, height)
		local view = gui.AbsoluteSize
		if view.X <= 0 or view.Y <= 0 then
			local camera = Workspace.CurrentCamera
			view = camera and camera.ViewportSize or Vector2.new(1280, 720)
		end
		local at, size = sheet.Position, sheet.Size
		local x = at.X.Offset + size.X.Offset + 8
		if x + WIDTH > view.X then
			x = at.X.Offset - WIDTH - 8
		end
		height = math.min(height, view.Y) -- the rows scroll inside
		panel.Size = UDim2.fromOffset(WIDTH, height)
		panel.Position = UDim2.fromOffset(
			math.clamp(x, 0, math.max(0, view.X - WIDTH)),
			math.clamp(at.Y.Offset, 0, math.max(0, view.Y - height))
		)
	end

	local function show(sheet)
		local rowsHeight = render()
		if rowsHeight == 0 then
			return
		end
		watched = sheet
		place(sheet, TITLE_HEIGHT + rowsHeight)
		panel.Visible = true
		table.insert(
			connections,
			sheet:GetPropertyChangedSignal("Visible"):Connect(function()
				if not sheet.Visible then
					hide()
				end
			end)
		)
		-- Another body has other rows, so the panel is placed again too.
		local function redraw()
			local height = TITLE_HEIGHT + render()
			if watched then
				place(watched, height)
			end
		end
		for _, attribute in LookData.ATTRIBUTES do
			table.insert(connections, player:GetAttributeChangedSignal(attribute):Connect(redraw))
		end
		-- A change of race or figure redraws the rows; a new character closes the sheet, and with it this panel.
		local character = player.Character
		if character then
			for _, attribute in { "RaceId", "EldoriaFigure" } do
				table.insert(connections, character:GetAttributeChangedSignal(attribute):Connect(redraw))
			end
		end
	end

	close.MouseButton1Click:Connect(hide)
	EldoriaInput.registerPanel({ frame = panel, close = hide })

	return {
		toggle = function(sheet)
			if panel.Visible then
				hide()
			else
				show(sheet)
			end
		end,
	}
end

return LookPanel
