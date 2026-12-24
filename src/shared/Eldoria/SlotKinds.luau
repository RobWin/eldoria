--!strict
--[[
	Slot kinds (issue #33 presentation, pure data and rules, no Roblox services, no requires).
	A weapon, a tool, a healing and a mana slot each look different, so the player sees at a glance where something
	belongs: an icon drawn from Frames (no font glyph, no asset id), a colour and a short label.
	Used by the hotbar (slots 1-5) and by the weapon and tool cells of the equipment panel.

	Hotbar rules: 1 and 2 are the worn weapons, 3 the worn tool (the server selects them), 4 uses the best healing
	item through the same path as the quick-heal key (client QuickHeal), 5 is a mana placeholder that does nothing.
	Keys and taps on 4 and 5 never reach the server's SelectSlot.

	Icon parts are { x, y, w, h, round, rotation }: centre and size as fractions of the square icon (0..1), rotation in
	degrees. Colours are { r, g, b } (0..255).
]]

export type Part = { x: number, y: number, w: number, h: number, round: boolean, rot: number }
export type Kind = { id: string, label: string, color: { number }, parts: { Part } }

local SlotKinds = {}

SlotKinds.ORDER = { "weapon", "tool", "healing", "mana" }

SlotKinds.HEAL_SLOT = 4
SlotKinds.MANA_SLOT = 5

local function part(x: number, y: number, w: number, h: number, round: boolean?, rot: number?): Part
	return { x = x, y = y, w = w, h = h, round = round == true, rot = rot or 0 }
end

local KINDS: { [string]: Kind } = {
	weapon = {
		id = "weapon",
		label = "Weapon",
		color = { 214, 96, 80 },
		-- A sword pointing up and to the right: blade, guard, grip, pommel.
		parts = {
			part(0.57, 0.42, 0.13, 0.62, false, 45),
			part(0.40, 0.62, 0.38, 0.09, false, 45),
			part(0.31, 0.71, 0.09, 0.2, false, 45),
			part(0.25, 0.77, 0.13, 0.13, true),
		},
	},
	tool = {
		id = "tool",
		label = "Tool",
		color = { 222, 168, 64 },
		-- A pickaxe: handle with a cross head at its top end.
		parts = {
			part(0.5, 0.56, 0.1, 0.72, false, 40),
			part(0.7, 0.3, 0.56, 0.14, false, 130),
		},
	},
	healing = {
		id = "healing",
		label = "Heal",
		color = { 98, 196, 112 },
		-- A cross.
		parts = {
			part(0.5, 0.5, 0.66, 0.22, false),
			part(0.5, 0.5, 0.22, 0.66, false),
		},
	},
	mana = {
		id = "mana",
		label = "Mana",
		color = { 92, 142, 236 },
		-- A drop: a diamond on a circle.
		parts = {
			part(0.5, 0.64, 0.5, 0.5, true),
			part(0.5, 0.4, 0.34, 0.34, false, 45),
		},
	},
}

function SlotKinds.get(kind: any): Kind?
	return if type(kind) == "string" then KINDS[kind] else nil
end

-- Kind of a hotbar slot (1-5), nil for anything else.
function SlotKinds.ofHotbarSlot(index: any): string?
	if index == 1 or index == 2 then
		return "weapon"
	elseif index == 3 then
		return "tool"
	elseif index == SlotKinds.HEAL_SLOT then
		return "healing"
	elseif index == SlotKinds.MANA_SLOT then
		return "mana"
	end
	return nil
end

-- Kind of an equipment panel slot: weapon1 and weapon2 are weapon slots, tool is the tool slot, nothing else has one.
function SlotKinds.ofEquipSlot(slot: any): string?
	if slot == "weapon1" or slot == "weapon2" then
		return "weapon"
	elseif slot == "tool" then
		return "tool"
	end
	return nil
end

-- What a key or tap on hotbar slot `index` does on the client: "select" (an intent to the server), "heal" (the shared
-- quick-heal path) or "none". With the UI kit failed the default Backpack owns the number keys, so nothing happens.
function SlotKinds.hotbarPress(index: any, kitFailed: boolean?): string
	if kitFailed == true then
		return "none"
	end
	if index == 1 or index == 2 or index == 3 then
		return "select"
	elseif index == SlotKinds.HEAL_SLOT then
		return "heal"
	end
	return "none"
end

-- Panel slots with a kind that an item can be worn in (the slots tapping would equip into), e.g. a sword: weapon1 and
-- weapon2. `core` is an EquipmentCore api (CATEGORY_SLOTS); armor and consumables give an empty list.
function SlotKinds.panelSlotsFor(def: any, core: any): { string }
	local out: { string } = {}
	if type(def) ~= "table" or def.Type ~= "Tool" or type(def.equipSlot) ~= "string" then
		return out
	end
	local categories = if type(core) == "table" then core.CATEGORY_SLOTS else nil
	local allowed = if type(categories) == "table" then categories[def.equipSlot] else nil
	if type(allowed) ~= "table" then
		return out
	end
	for _, slot in allowed do
		if SlotKinds.ofEquipSlot(slot) ~= nil then
			table.insert(out, slot)
		end
	end
	return out
end

return SlotKinds
