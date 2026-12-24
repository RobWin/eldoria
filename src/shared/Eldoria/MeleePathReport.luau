--!strict
--[[
	Eldoria - melee swing path report (pure text and rate limiting, no Roblox services).
	Builds the one diagnostic line the client prints so the Output shows which swing path ran:
	[Eldoria] melee swing path: <category> <weaponType> | poseRev=<n> | visual=<status or none> | gripPitch=<deg or none>
	category: procedural | authored-track | default-slash (<reason>).
	The caller owns the state table (weak-keyed by character) that shouldLog() reads and writes.
	See docs/MELEE-ANIMATION.md (Swing path log).
]]

local MeleePathReport = {}

MeleePathReport.PROCEDURAL = "procedural"
MeleePathReport.AUTHORED = "authored-track"
MeleePathReport.PREFIX = "[Eldoria] melee swing path: "

-- Fixed reasons of a default slash; "joint-missing:<part>" is built with jointMissing().
MeleePathReport.REASONS = {
	"no-animator-module",
	"no-writer",
	"no-pose-data",
	"layer-refused",
	"swing-false",
	"no-animation-config",
}

function MeleePathReport.jointMissing(part: string): string
	return "joint-missing:" .. part
end

-- reason: one of REASONS or jointMissing(part). Returns "default-slash (<reason>)".
function MeleePathReport.category(reason: string): string
	return "default-slash (" .. reason .. ")"
end

function MeleePathReport.isKnownReason(reason: string): boolean
	if table.find(MeleePathReport.REASONS, reason) then
		return true
	end
	return string.match(reason, "^joint%-missing:%S+$") ~= nil
end

-- Pitch in degrees of a grip CFrame (rotation about X, YXZ order); nil in = none, identity = 0.
function MeleePathReport.gripPitch(grip: any): number?
	if grip == nil then
		return nil
	end
	local rx = grip:ToEulerAnglesYXZ()
	local degrees = math.deg(rx)
	if math.abs(degrees) < 0.05 then
		return 0
	end
	return degrees
end

-- info: { category: string, weaponType: string?, poseRev: number, visual: string?, gripPitch: number? }
function MeleePathReport.describe(info: any): string
	local pitch = if type(info.gripPitch) == "number" then string.format("%.1f", info.gripPitch) else "none"
	return string.format(
		"%s%s %s | poseRev=%d | visual=%s | gripPitch=%s",
		MeleePathReport.PREFIX,
		info.category,
		tostring(info.weaponType or "none"),
		info.poseRev or 0,
		if type(info.visual) == "string" and info.visual ~= "" then info.visual else "none",
		pitch
	)
end

-- state: caller-owned table ([characterKey] = last category). True on the first swing of a character and
-- again only when its category changes. The weapon type and combo step are not part of the key.
function MeleePathReport.shouldLog(state: { [any]: string }, characterKey: any, category: string): boolean
	if state[characterKey] == category then
		return false
	end
	state[characterKey] = category
	return true
end

return MeleePathReport
