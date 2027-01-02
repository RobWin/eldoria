-- Studio-only native checks for a locally registered action clip.
local RunService = game:GetService("RunService")
local Provider = game:GetService("KeyframeSequenceProvider")

local Review = {}

local function lowY(part)
	local frame, half = part.CFrame, part.Size / 2
	return frame.Position.Y
		- math.abs(frame.RightVector.Y * half.X)
		- math.abs(frame.UpVector.Y * half.Y)
		- math.abs(frame.LookVector.Y * half.Z)
end

-- Metres in build_longsword_v3.py's Blender frame. Handle local -Z is
-- toward the tip. Adjacent blade boxes enclose successively thinner rings.
local ironSwordMesh = "rbxassetid://140629651417842"
local warAxeMesh = "rbxassetid://121498115759447"
local pommelY, tipY = -0.240, 1.075
local bands = {
	{ "hilt", pommelY, 0.240, 0.095, 0.447815 },
	{ "blade", 0.165, 0.400, 0.0220, 0.132 },
	{ "blade", 0.400, 0.760, 0.0208, 0.128 },
	{ "blade", 0.760, 0.960, 0.0180, 0.112 },
	{ "blade", 0.960, tipY, 0.0148, 0.074 },
}

function Review.ironSwordBands(handleSize)
	local xScale, yScale = handleSize.X / 0.095, handleSize.Y / 0.447815
	local zScale = handleSize.Z / (tipY - pommelY)
	local centre = (tipY + pommelY) / 2
	local result = {}
	for _, band in ipairs(bands) do
		local kind, from, to, widthX, widthY = table.unpack(band)
		table.insert(result, {
			kind = kind,
			z = (centre - (from + to) / 2) * zScale,
			size = Vector3.new(widthX * xScale, widthY * yScale, (to - from) * zScale),
		})
	end
	return result
end

-- Conservative head and shaft bounds from the registered axe source. These are collision probes,
-- not a per-triangle visible-mesh test. The shaft excludes the intentional off-hand grip.
local function warAxeBands()
	return {
		{ kind = "blade", y = 0, z = -1.25, size = Vector3.new(0.154, 1.334, 1.34) },
		{ kind = "hilt", y = 0.113, z = 0.2625, size = Vector3.new(0.154, 0.154, 3.375) },
	}
end

local function recordContact(region, elapsed, touching)
	if next(touching) == nil then
		return
	end
	region.samples += 1
	-- Gap tolerance joins samples one frame apart even if Studio drops a frame.
	local window = region.windows[#region.windows]
	if not window or elapsed - window.last > 0.05 then
		window = { first = elapsed, last = elapsed, parts = {} }
		table.insert(region.windows, window)
	end
	window.last = elapsed
	for name in pairs(touching) do
		window.parts[name] = (window.parts[name] or 0) + 1
	end
end

local function buildSequence(builder, poseData, clip)
	local order = {}
	for marker in pairs(clip.markers) do
		table.insert(order, marker)
	end
	table.sort(order)
	local previousOrder = poseData.MARKER_ORDER
	poseData.MARKER_ORDER = order
	local ok, sequence = pcall(builder.buildSequence, clip)
	poseData.MARKER_ORDER = previousOrder
	assert(ok, sequence)
	return sequence, order
end

-- A support interval here means the foot box is close to the test floor.
-- A step outside that band resets the anchor for the next interval.
local function sampleSupport(part, support, floorY)
	local y = lowY(part)
	if y - floorY > 0.06 then
		support.anchor = nil
		return y
	end
	local position = part.Position
	support.samples += 1
	if not support.anchor then
		support.anchor = position
	else
		local delta = position - support.anchor
		support.maxHorizontalDrift =
			math.max(support.maxHorizontalDrift, Vector2.new(delta.X, delta.Z).Magnitude)
	end
	return y
end

-- Prepare all tracks and probes before playback. All playable tracks in a
-- batch are fed the same native sequence and released on the same frame.
local function prepare(entry, animation, order)
	local rig, handle = entry.rig, entry.handle
	local grip = rig.RightHand:FindFirstChild("RightGrip")
	assert(grip and grip.Part1 == handle, "Review rig is missing the equipped handle")
	local animator = rig:FindFirstChildOfClass("Humanoid"):FindFirstChildOfClass("Animator")
	local track = animator:LoadAnimation(animation)
	track.Looped = false

	local report = {
		counts = {},
		markerTimes = {},
		samples = 0,
		contactSamples = 0,
		minFootY = math.huge,
		maxGripJointError = 0,
		maxTimeSkew = 0,
		contacted = {},
		feet = {
			left = { samples = 0, maxHorizontalDrift = 0 },
			right = { samples = 0, maxHorizontalDrift = 0 },
		},
		minFootYBefore = math.min(lowY(rig.RightFoot), lowY(rig.LeftFoot)),
	}
	if entry.captureFloor then
		report.floorTrace = {}
	end
	local floorY = entry.floorY or 0
	local leftGrip
	if entry.offhandTarget then
		leftGrip = rig.LeftHand:FindFirstChild("LeftGripAttachment")
		assert(leftGrip and leftGrip:IsA("Attachment"), "Missing left grip attachment")
		report.offhand = { maxStuds = 0, samplesOverTolerance = 0 }
	end
	report.minWorkingTipY = math.huge
	local session = { track = track, report = report, listeners = {}, previousQuery = {}, probes = {} }
	for _, name in ipairs(order) do
		table.insert(
			session.listeners,
			track:GetMarkerReachedSignal(name):Connect(function()
				report.counts[name] = (report.counts[name] or 0) + 1
				report.markerTimes[name] = track.TimePosition
				if entry.trail then
					entry.trail.Enabled = entry.trailState(entry.trail.Enabled, name)
				end
			end)
		)
	end

	if entry.trail then
		table.insert(
			session.listeners,
			track.Stopped:Connect(function()
				entry.trail.Enabled = false
			end)
		)
	end

	local targets = {}
	for _, part in ipairs(rig:GetDescendants()) do
		if
			part:IsA("MeshPart")
			and not part:FindFirstAncestorOfClass("Tool")
			and not part.Name:find("RightHand", 1, true)
			and not part:FindFirstChildWhichIsA("Bone", true)
		then
			targets[#targets + 1] = part
			session.previousQuery[part] = part.CanQuery
			part.CanQuery = true
		end
	end
	local options = OverlapParams.new()
	options.FilterType = Enum.RaycastFilterType.Include
	options.FilterDescendantsInstances = targets

	local probeBands = if handle.MeshId == ironSwordMesh
		then Review.ironSwordBands(handle.Size)
		elseif handle.MeshId == warAxeMesh then warAxeBands()
		else nil
	if probeBands then
		report.weaponRegions = {
			blade = { samples = 0, windows = {} },
			hilt = { samples = 0, windows = {} },
		}
		for _, band in ipairs(probeBands) do
			local part = Instance.new("Part")
			part.Name = "SwordReviewProbe"
			part.Size = band.size
			part.Transparency = 1
			part.Anchored = true
			part.CanCollide = false
			part.CanTouch = false
			part.CanQuery = false
			part.Parent = workspace
			table.insert(session.probes, { part = part, band = band })
		end
	end

	function session.sample()
		local elapsed = track.TimePosition
		if not track.IsPlaying or elapsed <= 0 then
			return
		end
		report.samples += 1
		local rightY = sampleSupport(rig.RightFoot, report.feet.right, floorY)
		local leftY = sampleSupport(rig.LeftFoot, report.feet.left, floorY)
		local footY = math.min(rightY, leftY)
		report.minFootY = math.min(report.minFootY, footY)
		if report.floorTrace then
			table.insert(report.floorTrace, { t = elapsed, y = footY })
		end

		local touching = workspace:GetPartsInPart(handle, options)
		if #touching > 0 then
			report.contactSamples += 1
			for _, part in ipairs(touching) do
				report.contacted[part.Name] = (report.contacted[part.Name] or 0) + 1
			end
		end
		if report.weaponRegions then
			local contacts = { blade = {}, hilt = {} }
			for _, probe in ipairs(session.probes) do
				probe.part.CFrame = handle.CFrame * CFrame.new(0, probe.band.y or 0, probe.band.z)
				for _, part in ipairs(workspace:GetPartsInPart(probe.part, options)) do
					local gripHand = handle.MeshId == warAxeMesh
						and probe.band.kind == "hilt"
						and string.find(part.Name, "LeftHand", 1, true)
					if not gripHand then
						contacts[probe.band.kind][part.Name] = true
					end
				end
			end
			for region, hits in pairs(contacts) do
				recordContact(report.weaponRegions[region], elapsed, hits)
			end
		end

		local tip = handle.CFrame:PointToWorldSpace(Vector3.new(0, 0, -handle.Size.Z / 2))
		report.minWorkingTipY = math.min(report.minWorkingTipY, tip.Y)
		if leftGrip then
			local target = handle.CFrame:PointToWorldSpace(entry.offhandTarget)
			local errorStuds = (leftGrip.WorldPosition - target).Magnitude
			report.offhand.maxStuds = math.max(report.offhand.maxStuds, errorStuds)
			if errorStuds > 0.12 then
				report.offhand.samplesOverTolerance += 1
			end
		end

		local distance = ((grip.Part0.CFrame * grip.C0).Position - (grip.Part1.CFrame * grip.C1).Position).Magnitude
		report.maxGripJointError = math.max(report.maxGripJointError, distance)
	end
	return session
end

function Review.measureTogether(builder, poseData, clip, entries)
	assert(RunService:IsStudio() and RunService:IsRunning() and game.PlaceId == 0 and game.GameId == 0)
	assert(#entries > 0, "Provide one or more review rigs")
	local sessions, reports, resources = {}, {}, {}
	local function nativeAnimation(variant)
		local resource = resources[variant]
		if resource then
			return resource.animation, resource.order
		end
		local sequence, order = buildSequence(builder, poseData, variant)
		local animation = Instance.new("Animation")
		resources[variant] = { animation = animation, sequence = sequence, order = order }
		animation.AnimationId = tostring(Provider:RegisterKeyframeSequence(sequence))
		return animation, order
	end

	local ok, err = pcall(function()
		local seen = {}
		for _, entry in ipairs(entries) do
			assert(not seen[entry.rig], "Duplicate review rig")
			seen[entry.rig] = true
			local variant = entry.clip or clip
			assert(variant.duration == clip.duration, "Variant duration must match the comparison clip")
			for marker, time in pairs(clip.markers) do
				assert(variant.markers[marker] == time, "Variant marker time must match the comparison clip")
			end
			for marker in pairs(variant.markers) do
				assert(clip.markers[marker] ~= nil, "Unexpected marker in variant")
			end
			local animation, order = nativeAnimation(variant)
			table.insert(sessions, prepare(entry, animation, order))
		end
		for _, session in ipairs(sessions) do
			session.track:Play(0, 1, 0)
		end
		local loadDeadline = os.clock() + 5
		while true do
			local ready = true
			for _, session in ipairs(sessions) do
				ready = ready and session.track.Length > 0
			end
			if ready then
				break
			end
			assert(os.clock() < loadDeadline, "Native track did not load")
			RunService.Heartbeat:Wait()
		end
		for _, session in ipairs(sessions) do
			session.track.TimePosition = 0
			session.track:AdjustSpeed(1)
		end
		local deadline = os.clock() + clip.duration + 0.15
		local maxSkew = 0
		while os.clock() < deadline do
			RunService.Heartbeat:Wait()
			local earliest, latest = math.huge, -math.huge
			for _, session in ipairs(sessions) do
				if session.track.IsPlaying then
					local elapsed = session.track.TimePosition
					earliest, latest = math.min(earliest, elapsed), math.max(latest, elapsed)
				end
				session.sample()
			end
			if latest >= earliest then
				maxSkew = math.max(maxSkew, latest - earliest)
			end
		end
		for _, session in ipairs(sessions) do
			session.report.maxTimeSkew = maxSkew
		end
	end)

	for _, session in ipairs(sessions) do
		for part, canQuery in pairs(session.previousQuery) do
			part.CanQuery = canQuery
		end
		for _, probe in ipairs(session.probes) do
			probe.part:Destroy()
		end
		for _, listener in ipairs(session.listeners) do
			listener:Disconnect()
		end
		session.track:Stop(0)
		session.track:Destroy()
		session.report.feet.left.anchor = nil
		session.report.feet.right.anchor = nil
		table.insert(reports, session.report)
	end
	for _, resource in pairs(resources) do
		resource.animation:Destroy()
		resource.sequence:Destroy()
	end
	assert(ok, err)
	for _, report in ipairs(reports) do
		assert(report.samples > 0, "No native animation samples collected")
	end
	return reports
end

function Review.measure(builder, poseData, clip, rig, handle, captureFloor)
	return Review.measureTogether(builder, poseData, clip, {
		{ rig = rig, handle = handle, captureFloor = captureFloor },
	})[1]
end

-- Maintain the clip's pose and timing while correcting the measured floor
-- offset. Used only for an A/B review with the same rig and weapon.
function Review.liftPelvis(clip, studs)
	local candidate = table.clone(clip)
	candidate.keyframes = table.clone(clip.keyframes)
	for i, frame in ipairs(clip.keyframes) do
		if frame.poses.LowerTorso then
			local copy = table.clone(frame)
			copy.poses = table.clone(frame.poses)
			copy.poses.LowerTorso = table.clone(frame.poses.LowerTorso)
			copy.poses.LowerTorso.y = (frame.poses.LowerTorso.y or 0) + studs
			candidate.keyframes[i] = copy
		end
	end
	return candidate
end

function Review.adjustArm(clip, shoulderRoll, wristPitch)
	local clone = table.clone(clip)
	clone.keyframes = {}
	for i, key in clip.keyframes do
		local t = math.clamp(math.min(key.time, clip.duration - key.time) / 0.3, 0, 1)
		local weight = t * t * (3 - 2 * t)
		local k = table.clone(key)
		k.poses = table.clone(key.poses)
		if k.poses.RightUpperArm then
			k.poses.RightUpperArm = table.clone(k.poses.RightUpperArm)
			k.poses.RightUpperArm.rz = (k.poses.RightUpperArm.rz or 0) + shoulderRoll * weight
		end
		if k.poses.RightHand then
			k.poses.RightHand = table.clone(k.poses.RightHand)
			k.poses.RightHand.rx = (k.poses.RightHand.rx or 0) + wristPitch * weight
		end
		clone.keyframes[i] = k
	end
	return clone
end

-- Use the native run's time-stamped foot bounds to raise the pelvis only
-- around samples where a foot box dipped below the floor.
function Review.correctFloor(clip, trace)
	local candidate = table.clone(clip)
	candidate.keyframes = table.clone(clip.keyframes)
	local maxLift = 0
	for i, frame in ipairs(clip.keyframes) do
		if frame.poses.LowerTorso then
			local maximum = 0
			for _, row in ipairs(trace) do
				local distance = math.abs(row.t - frame.time)
				local weight = math.clamp((0.095 - distance) / 0.065, 0, 1)
				maximum = math.max(maximum, math.max(0, 0.008 - row.y) * weight)
			end
			if maximum > 0 then
				local copy = table.clone(frame)
				copy.poses = table.clone(frame.poses)
				copy.poses.LowerTorso = table.clone(frame.poses.LowerTorso)
				copy.poses.LowerTorso.y = (frame.poses.LowerTorso.y or 0) + maximum
				candidate.keyframes[i] = copy
				maxLift = math.max(maxLift, maximum)
			end
		end
	end
	return candidate, maxLift
end

return Review
