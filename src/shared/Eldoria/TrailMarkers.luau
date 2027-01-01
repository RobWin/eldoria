--!strict
-- Weapon-trail state and visuals for melee KeyframeMarkers. Presentation only:
-- markers never trigger a CombatSwing send (hitDelay in MeleeAnimations is the single authority).
--
--   TrailOn                 -> on  (start of the strike)
--   Hit                     -> on  (idempotent; fallback for older sequences that have only Hit/End)
--   TrailOff, End, Stopped  -> off ("Stopped" = track stopped or animator cleanup)
--   anything else           -> unchanged
--
-- Hitstop (speed 0 on Action tracks) only delays markers; it does not reorder them, so it is irrelevant
-- here. If Hit and TrailOff share one time the engine order decides; authored data keeps Hit < TrailOff.

local TrailMarkers = {}

-- Marker names MeleeAnimator listens to (GetMarkerReachedSignal).
TrailMarkers.MARKERS = { "TrailOn", "Hit", "TrailOff", "End" }

local ON = { TrailOn = true, Hit = true }
local OFF = { TrailOff = true, End = true, Stopped = true }

-- The streak covers only the outer blade: this share of the blade length, at most this many studs.
TrailMarkers.SPAN_SHARE = 0.35
TrailMarkers.SPAN_MAX = 1.0

-- Where the streak begins and ends along the blade axis, in studs from the part's middle towards the tip.
-- length: size of the part along that axis. The streak ends at the tip.
function TrailMarkers.bladeSpan(length: number): (number, number)
	local tip = length / 2
	return tip - math.min(length * TrailMarkers.SPAN_SHARE, TrailMarkers.SPAN_MAX), tip
end

-- Returns the trail state after `event`, given the current state.
function TrailMarkers.next(current: boolean, event: string): boolean
	if ON[event] then
		return true
	elseif OFF[event] then
		return false
	end
	return current
end

-- Registered IronSword, centred in its code-mesh Handle along local -Z.
-- Source pommel/end/blade start in metres: -0.240 / 1.075 / 0.165.
function TrailMarkers.ironSwordSpan(length: number): (number, number)
	return length * ((0.165 - (1.075 - 0.240) / 2) / 1.315), length / 2
end

function TrailMarkers.attach(tool: Tool, useIronSwordSpan: boolean?, api: any): Trail?
	local part = tool:FindFirstChild("Blade") or tool:FindFirstChild("Handle")
	if not part or not part:IsA("BasePart") then
		return nil
	end
	local existing = part:FindFirstChild("EldoriaMeleeTrail")
	if existing and existing:IsA("Trail") then
		return existing
	end
	local alongY = part.Name == "Handle" and tool:GetAttribute("BladeAlongHandleY") == true
	local blade = if alongY then api.Vector3.new(0, 1, 0) else api.Vector3.new(0, 0, -1)
	local base, tip = TrailMarkers.bladeSpan(if alongY then part.Size.Y else part.Size.Z)
	local ironSword = useIronSwordSpan
		and not alongY
		and part:IsA("MeshPart")
		and part.Name == "Handle"
		and part.MeshId == "rbxassetid://140629651417842"
	if ironSword then
		base, tip = TrailMarkers.ironSwordSpan(part.Size.Z)
	end
	local a0 = api.Instance.new("Attachment")
	a0.Name = "EldoriaTrailTip"
	a0.Position = blade * tip
	a0.Parent = part
	local a1 = api.Instance.new("Attachment")
	a1.Name = "EldoriaTrailBase"
	a1.Position = blade * base
	a1.Parent = part
	local trail = api.Instance.new("Trail")
	trail.Name = "EldoriaMeleeTrail"
	trail.Attachment0 = a0
	trail.Attachment1 = a1
	trail.Lifetime = 0.12
	trail.Color = api.ColorSequence.new(api.Color3.fromRGB(150, 158, 168))
	trail.Transparency = api.NumberSequence.new(if ironSword then 0.34 else 0.5, 1)
	trail.WidthScale = api.NumberSequence.new(1, 0.15)
	trail.Enabled = false
	trail.Parent = part
	return trail
end

return TrailMarkers
