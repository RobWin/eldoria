--!strict
--[[
	BowAmmo: the quiver as the server last told it, for the bow's prediction only (presentation; the server spends and refuses).
	EldoriaClient feeds it from its FIRST SyncInventory listener, so the bow connects no listener of its own that could
	swallow the queued sync of the join. The state lives in this module and so survives whichever script starts first.
	"Known" means a sync arrived, even an empty one. The projection leaves out items at 0.
	The way back: warnEmpty asks EldoriaClient (install) for the HUD note "No arrows" or "No bolts".
]]

local BowAmmo = {}

local counts: { [string]: number } = {}
local known = false
local revision = 0

BowAmmo.NOTE_SECONDS = 3 -- the same note at most once in this time (as long as it stays on screen)
local BOLT = "CrossbowBolt"
local showNote: ((key: string) -> ())? = nil
local notedAt: { [string]: number } = {} -- [Loc key]

-- Keeps its own copy: the table of the UI is never shared nor mutated.
function BowAmmo.set(inventory: any)
	if type(inventory) ~= "table" then
		return
	end
	local copy: { [string]: number } = {}
	for itemId, count in pairs(inventory) do
		if type(itemId) == "string" and type(count) == "number" then
			copy[itemId] = count
		end
	end
	counts = copy
	known = true
	revision += 1
end

function BowAmmo.count(itemId: string): number?
	return counts[itemId]
end

function BowAmmo.known(): boolean
	return known
end

-- Rises with every sync, so a holder of local overrides knows when to drop them.
function BowAmmo.revision(): number
	return revision
end

-- show(key): puts the text of this Loc key on the HUD.
function BowAmmo.install(show: (key: string) -> ())
	showNote = show
end

function BowAmmo.warnEmpty(ammoId: string)
	local key = if ammoId == BOLT then "combat.no_bolts" else "combat.no_arrows"
	local now = os.clock()
	local last = notedAt[key]
	if not showNote or (last and now - last < BowAmmo.NOTE_SECONDS) then
		return
	end
	notedAt[key] = now
	showNote(key)
end

return BowAmmo
