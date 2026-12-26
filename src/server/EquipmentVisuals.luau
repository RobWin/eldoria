--!strict
--[[
	Equipment visuals S5b (docs/INVENTORY-DESIGN.md "S5b"): server applier that SHOWS worn armor on the
	R15 character. DISPLAY ONLY, never authoritative: it reads the equipment owner's view and writes
	nothing back; no durable value depends on it. Placeholder primitives from EquipmentVisualDefs.

	EquipmentVisuals.start(deps) -> controller { markDirty(p), refresh(), forget(p), destroy() }
	  deps.view(p) -> { { slot, instanceId, itemId } }  (required; EquipmentOwner view)
	  deps.warn(text)                                    (optional diagnostics sink)
	  deps.defs / deps.resolver                          (optional; default ReplicatedStorage.Eldoria)
	  deps.mesh(itemId) -> (part clone, { size }) or nil  (optional; instead of the primitives, defs with a mesh fit)
	markDirty only sets a per-player dirty flag and schedules ONE coalesced task.defer per player, so
	it never yields inside the owner call chain (EquipmentOwner onChanged). Players are tracked only
	from PlayerAdded to PlayerRemoving; markDirty/forget for an untracked player are ignored.

	refresh marks every tracked player dirty (a mesh became ready).

	EquipmentVisuals.apply(character, list, defs, resolver, mesh?) rebuilds synchronously:
	  1. restores every piece this applier hid (EldoriaHiddenBy / EldoriaPrevTransparency),
	  2. destroys the old Folder EldoriaArmor (ALWAYS: ApplyRaceAppearance recolours every BasePart and
	     destroys Accessories, so a rebuild never skips as "unchanged"),
	  3. resolves build/hide lists (EquipmentVisualResolver) against the hideable race pieces,
	  4. builds one Model Armor_<slot> per worn slot off-tree (parts welded with Weld to the R15 limbs,
	     C0 = offset x the limb's CURRENT Size; missing limbs are skipped) and parents the folder once,
	  5. hides matching race pieces, and every hideable piece that is not a race feature
	     (EldoriaHiddenBy = "base": the character wears only what is equipped; underclothes are never hidden), ONLY by
	     Transparency = 1 (never destroyed). Hideable: direct
	     children named in REMOVABLE_PARTS (copy of EldoriaRaceSystem) and Accessories with the
	     attribute EldoriaOutfit (all their BaseParts).
	Rebuild triggers: markDirty (owner state write), CharacterAdded (respawn with existing equipment)
	and the character attribute EldoriaAppearanceRev (bumped last in EldoriaRaceSystem applyRace).
	A character that wears a figure (attribute EldoriaFigure) shows only the offhand slot: the armor primitives do not fit
	the figure, the shield stays because ShieldWatch reads Armor_offhand.
	A character without a Parent stays dirty and retries ONCE through a single AncestryChanged handler.
All connections are disconnected on CharacterRemoving / Destroying, PlayerRemoving and destroy().
]]

local EquipmentVisuals = {}

-- Same names as EldoriaRaceSystem REMOVABLE_PARTS (a test keeps both lists equal).
local REMOVABLE_PARTS: { [string]: boolean } = {
	Hair = true,
	LongHair = true,
	ElfEar = true,
	Cloak = true,
	Circlet = true,
	Beard = true,
	BeardBraid = true,
	Pauldron = true,
	Belt = true,
	ShoulderGuard = true,
	Brow = true,
	Tusk = true,
	Braid = true,
	FurPauldron = true,
	IronPauldron = true,
}

local SHAPES: { [string]: boolean } = { Block = true, Ball = true, Cylinder = true }

local FOLDER_NAME = "EldoriaArmor"
local MIN_SIZE = 0.05
-- The default R15 forearm: a figure's thinner arm must not shrink the shield.
local SHIELD_REFERENCE = { x = 1.001, y = 1.118, z = 1.002 }

local function finite(x: any): boolean
	return type(x) == "number" and x == x and x > -math.huge and x < math.huge
end

-- Hideable race pieces: { { name, token, parts = { BasePart } } }.
local function hideablePieces(character: any, defs: any): { any }
	local pieces = {}
	for _, child in character:GetChildren() do
		local parts = {}
		if child:IsA("BasePart") and REMOVABLE_PARTS[child.Name] then
			table.insert(parts, child)
		elseif child:IsA("Accessory") and child:GetAttribute("EldoriaOutfit") ~= nil then
			for _, d in child:GetDescendants() do
				if d:IsA("BasePart") then
					table.insert(parts, d)
				end
			end
		end
		if #parts > 0 then
			local token = defs.outfitToken(child.Name)
			table.insert(pieces, { name = child.Name, token = token, parts = parts })
		end
	end
	return pieces
end

-- Undo every hide of this applier (any hideable piece carrying EldoriaHiddenBy).
local function restoreHidden(character: any, defs: any)
	for _, piece in hideablePieces(character, defs) do
		for _, part in piece.parts do
			if part:GetAttribute("EldoriaHiddenBy") ~= nil then
				local prev = part:GetAttribute("EldoriaPrevTransparency")
				part.Transparency = if finite(prev) then prev else 0
				part:SetAttribute("EldoriaHiddenBy", nil)
				part:SetAttribute("EldoriaPrevTransparency", nil)
			end
		end
	end
end

-- The uploaded mesh of the item on its limb, in studs. False = not loaded or no such limb: the primitives are built.
local function buildMesh(character: any, item: any, meshOf: any, model: any): boolean
	local fit = item.spec.mesh
	local limb = fit and meshOf and character:FindFirstChild(fit.attachTo)
	if not limb or not limb:IsA("BasePart") then
		return false
	end
	local part, entry = meshOf(item.itemId)
	if not part or not entry then
		return false
	end
	part.Name = "ArmorPart1"
	part.Size = Vector3.new(entry.size.x, entry.size.y, entry.size.z)
	part.Anchored = false
	part.Massless = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	local c0 = CFrame.Angles(0, 0, math.rad(fit.rollDeg))
		* CFrame.new(fit.offset.x, fit.offset.y, fit.offset.z)
	part.CFrame = limb.CFrame * c0
	local weld = Instance.new("Weld")
	weld.Name = "ArmorWeld"
	weld.Part0 = limb
	weld.Part1 = part
	weld.C0 = c0
	weld.Parent = part
	part.Parent = model
	return true
end

-- sizeFrom: limb size for the part sizes instead of the real limb's; offsets always follow the real limb.
local function buildSlot(character: any, item: any, defs: any, sizeFrom: any?, meshOf: any): any
	local model = Instance.new("Model")
	model.Name = "Armor_" .. item.slot
	model:SetAttribute("Slot", item.slot)
	model:SetAttribute("ItemId", item.itemId)
	model:SetAttribute("EldoriaArmorVisual", true)
	if buildMesh(character, item, meshOf, model) then
		return model
	end
	local spec = item.spec
	local c = defs.color(spec.colorKey) or { r = 128, g = 128, b = 128 }
	local color = Color3.fromRGB(c.r, c.g, c.b)
	for i, p in spec.parts do
		if i > defs.MAX_PARTS then
			break
		end
		local limb = character:FindFirstChild(p.attachTo)
		if limb ~= nil and limb:IsA("BasePart") and SHAPES[p.shape] then
			local ls = limb.Size
			local from = sizeFrom or ls
			local sx, sy, sz = p.size.x * from.X, p.size.y * from.Y, p.size.z * from.Z
			local ox, oy, oz = p.offset.x * ls.X, p.offset.y * ls.Y, p.offset.z * ls.Z
			local rot = p.rotation
			local rx, ry, rz = 0, 0, 0
			if rot ~= nil then
				rx, ry, rz = math.rad(rot.x), math.rad(rot.y), math.rad(rot.z)
			end
			if
				finite(sx)
				and finite(sy)
				and finite(sz)
				and finite(ox)
				and finite(oy)
				and finite(oz)
				and finite(rx)
				and finite(ry)
				and finite(rz)
			then
				local part = Instance.new("Part")
				part.Name = "ArmorPart" .. i
				part.Shape = (Enum.PartType :: any)[p.shape]
				part.Size =
					Vector3.new(math.max(sx, MIN_SIZE), math.max(sy, MIN_SIZE), math.max(sz, MIN_SIZE))
				part.Color = color
				part.Material = Enum.Material.SmoothPlastic
				part.Anchored = false
				part.Massless = true
				part.CanCollide = false
				part.CanTouch = false
				part.CanQuery = false
				local c0 = CFrame.new(ox, oy, oz)
				if rot ~= nil then
					c0 = c0 * CFrame.Angles(rx, ry, rz)
				end
				part.CFrame = limb.CFrame * c0
				local weld = Instance.new("Weld")
				weld.Name = "ArmorWeld"
				weld.Part0 = limb
				weld.Part1 = part
				weld.C0 = c0
				weld.Parent = part
				part.Parent = model
			end
		end
	end
	return model
end

-- Synchronous rebuild (see the header). Returns the new folder.
function EquipmentVisuals.apply(character: any, list: any, defs: any, resolver: any, meshOf: any?): any
	restoreHidden(character, defs)
	local old = character:FindFirstChild(FOLDER_NAME)
	while old ~= nil do
		old:Destroy()
		old = character:FindFirstChild(FOLDER_NAME)
	end
	local pieces = hideablePieces(character, defs)
	local tokens = {}
	for _, piece in pieces do
		if piece.token ~= nil then
			table.insert(tokens, { name = piece.name, token = piece.token })
		end
	end
	local result = resolver.resolve(list, character:GetAttribute("RaceId"), tokens, defs)

	local folder = Instance.new("Folder")
	folder.Name = FOLDER_NAME
	local figure = character:GetAttribute("EldoriaFigure") ~= nil
	local shieldSize = Vector3.new(SHIELD_REFERENCE.x, SHIELD_REFERENCE.y, SHIELD_REFERENCE.z)
	for i, item in result.build do
		if i > defs.MAX_SLOTS then
			break
		end
		if figure and item.slot ~= "offhand" then
			continue
		end
		buildSlot(character, item, defs, if figure then shieldSize else nil, meshOf).Parent = folder
	end

	local hideBy: { [string]: string } = {}
	for _, h in result.hide do
		hideBy[h.token] = h.bySlot
	end
	for _, piece in pieces do
		if defs.isUnderclothes(piece.name) then
			continue -- neither an item token nor the base rule hides underclothes
		end
		local bySlot = piece.token and hideBy[piece.token]
		-- Underclothes: kit clothing and armor never show by themselves, only race features do.
		if bySlot == nil and not defs.isRaceFeature(piece.name) then
			bySlot = "base"
		end
		if bySlot ~= nil then
			for _, part in piece.parts do
				if part:GetAttribute("EldoriaHiddenBy") == nil then
					part:SetAttribute("EldoriaPrevTransparency", part.Transparency)
				end
				part:SetAttribute("EldoriaHiddenBy", bySlot)
				part.Transparency = 1
			end
		end
	end
	folder.Parent = character -- built off-tree, parented once
	return folder
end

export type Controller = {
	markDirty: (player: any) -> (),
	refresh: () -> (),
	forget: (player: any) -> (),
	destroy: () -> (),
}

function EquipmentVisuals.start(deps: any): Controller
	assert(type(deps) == "table", "deps required")
	assert(type(deps.view) == "function", "deps.view required")
	assert(deps.warn == nil or type(deps.warn) == "function", "deps.warn must be a function or nil")
	local view = deps.view
	local warnSink = deps.warn or warn
	-- Test seams: deps.players / deps.task replace the engine services (production passes neither).
	local task = deps.task or task
	local Players = deps.players or game:GetService("Players")
	local defs = deps.defs
	local resolver = deps.resolver
	if defs == nil or resolver == nil then
		local Eldoria = game:GetService("ReplicatedStorage"):WaitForChild("Eldoria")
		defs = defs or require(Eldoria:WaitForChild("EquipmentVisualDefs")) :: any
		resolver = resolver or require(Eldoria:WaitForChild("EquipmentVisualResolver")) :: any
	end

	local function report(text: string)
		pcall(warnSink, "[Eldoria] equipment visuals: " .. text)
	end

	-- [player] = { dirty, scheduled, thread, character, charConns, playerConns }
	local tracked: { [any]: any } = {}

	local function disconnectAll(list: { any })
		for _, conn in list do
			conn:Disconnect()
		end
		table.clear(list)
	end

	local markDirty: (player: any) -> ()

	local function flush(player: any, rec: any)
		rec.scheduled = false
		rec.thread = nil
		if tracked[player] ~= rec or not rec.dirty then
			return
		end
		local character = rec.character
		if character == nil then
			rec.dirty = false
			return
		end
		if character.Parent == nil then
			-- Not parented yet: stay dirty and retry ONCE when the character enters the tree.
			if rec.parentConn == nil then
				local conn: any
				conn = character.AncestryChanged:Connect(function()
					-- AncestryChanged also fires on Destroying: only a parented, still-current character retries.
					if character.Parent == nil or rec.character ~= character then
						return
					end
					conn:Disconnect()
					rec.parentConn = nil
					local at = table.find(rec.charConns, conn)
					if at ~= nil then
						table.remove(rec.charConns, at)
					end
					markDirty(player)
				end)
				rec.parentConn = conn
				table.insert(rec.charConns, conn)
			end
			return
		end
		rec.dirty = false
		local okView, list = pcall(view, player)
		if not okView or type(list) ~= "table" then
			report("view failed: " .. tostring(list))
			list = {}
		end
		local ok, err = pcall(EquipmentVisuals.apply, character, list, defs, resolver, deps.mesh)
		if not ok then
			report("rebuild failed: " .. tostring(err))
		end
	end

	function markDirty(player: any)
		local rec = tracked[player]
		if rec == nil then
			return
		end
		rec.dirty = true
		if rec.scheduled then
			return
		end
		rec.scheduled = true
		rec.thread = task.defer(flush, player, rec)
	end

	-- Cancels the pending coalesced flush (if any) and drops the dirty flag.
	local function cancelPending(rec: any)
		if rec.thread ~= nil then
			pcall(task.cancel, rec.thread)
			rec.thread = nil
		end
		rec.scheduled = false
		rec.dirty = false
	end

	local function unbindCharacter(rec: any)
		disconnectAll(rec.charConns)
		rec.parentConn = nil
		rec.character = nil
		cancelPending(rec)
	end

	local function bindCharacter(player: any, rec: any, character: any)
		unbindCharacter(rec)
		rec.character = character
		table.insert(
			rec.charConns,
			character:GetAttributeChangedSignal("EldoriaAppearanceRev"):Connect(function()
				markDirty(player)
			end)
		)
		table.insert(
			rec.charConns,
			character.Destroying:Connect(function()
				if rec.character == character then
					unbindCharacter(rec)
				end
			end)
		)
		markDirty(player)
	end

	local function forget(player: any)
		local rec = tracked[player]
		if rec == nil then
			return
		end
		tracked[player] = nil
		unbindCharacter(rec)
		disconnectAll(rec.playerConns)
		cancelPending(rec)
	end

	local function track(player: any)
		if tracked[player] ~= nil then
			return
		end
		local rec = {
			dirty = false,
			scheduled = false,
			thread = nil,
			parentConn = nil,
			character = nil,
			charConns = {},
			playerConns = {},
		}
		tracked[player] = rec
		table.insert(
			rec.playerConns,
			player.CharacterAdded:Connect(function(character)
				bindCharacter(player, rec, character)
			end)
		)
		table.insert(
			rec.playerConns,
			player.CharacterRemoving:Connect(function(character)
				if rec.character == character then
					unbindCharacter(rec)
				end
			end)
		)
		if player.Character ~= nil then
			bindCharacter(player, rec, player.Character)
		end
	end

	local rootConns = {
		Players.PlayerAdded:Connect(track),
		Players.PlayerRemoving:Connect(forget),
	}
	for _, player in Players:GetPlayers() do
		track(player)
	end

	local controller = {} :: Controller
	controller.markDirty = markDirty
	function controller.refresh()
		for player in tracked do
			markDirty(player)
		end
	end
	controller.forget = forget
	function controller.destroy()
		disconnectAll(rootConns)
		local players = {}
		for player in tracked do
			table.insert(players, player)
		end
		for _, player in players do
			forget(player)
		end
	end
	return controller
end

return EquipmentVisuals
