--!strict
--[[
	The Tools of a player follow the worn hand slots (weapon1, weapon2, tool). Server side, PURE: the world is injected.
	A Tool is only a derived view: it carries the attributes HandSlot and InstanceId, and a unit in the grid never has one.

	reconcile is the ONE place that creates and destroys them. It compares the Tools in the character and the Backpack with
	what is worn, so every way to lose a piece (unequip, swap, drop, departure, death, load) needs no case of its own.

	deps:
	  worn(player) -> { { slot, instanceId, itemId } }   Port.wornPieces; a raise changes nothing
	  tools(player) -> { Tool }                          the game's own Tools in the character and the Backpack
	  canHold(player) -> boolean                         living character and a Backpack; without it nothing is created
	  make(player, piece)                                creates the tagged Tool in the Backpack
]]

local HandTools = {}

HandTools.SLOT_ATTRIBUTE = "HandSlot"
HandTools.INSTANCE_ATTRIBUTE = "InstanceId"
HandTools.SLOTS = { "weapon1", "weapon2", "tool" }

type Piece = { slot: string, instanceId: string, itemId: string }

-- Whether tool stands for exactly this worn piece.
function HandTools.matches(tool: any, piece: Piece): boolean
	return tool:GetAttribute(HandTools.SLOT_ATTRIBUTE) == piece.slot
		and tool:GetAttribute(HandTools.INSTANCE_ATTRIBUTE) == piece.instanceId
end

-- Whether tool stands for one of the worn pieces (slot and stack id both match).
function HandTools.isWornTool(tool: any, pieces: { Piece }): boolean
	for _, piece in ipairs(pieces) do
		if HandTools.matches(tool, piece) then
			return true
		end
	end
	return false
end

-- Notice for a Tool the guard takes out of the hand: a worn piece blocked by the two-handed rule, or one of no worn piece.
function HandTools.guardNotice(wasWorn: boolean): string
	return if wasWorn then "Two-handed weapon: take off your shield first" else "That weapon is not equipped"
end

function HandTools.reconcile(deps: any, player: any)
	local missing: { [string]: Piece } = {}
	for _, piece in ipairs(deps.worn(player)) do
		if table.find(HandTools.SLOTS, piece.slot) then
			missing[piece.slot] = piece
		end
	end
	for _, tool in ipairs(deps.tools(player)) do
		local piece = missing[tool:GetAttribute(HandTools.SLOT_ATTRIBUTE) or ""]
		if piece and HandTools.matches(tool, piece) then
			missing[piece.slot] = nil
		else
			tool:Destroy()
		end
	end
	if next(missing) == nil or not deps.canHold(player) then
		return
	end
	for _, slot in ipairs(HandTools.SLOTS) do
		if missing[slot] then
			deps.make(player, missing[slot])
		end
	end
end

return HandTools
