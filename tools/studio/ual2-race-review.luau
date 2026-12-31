-- Studio-only native checks for a locally registered action clip.
local RunService = game:GetService("RunService")
local Provider = game:GetService("KeyframeSequenceProvider")

local Review = {}

local function lowY(part)
	local frame, half = part.CFrame, part.Size / 2
	return frame.Position.Y - math.abs(frame.RightVector.Y * half.X)
		- math.abs(frame.UpVector.Y * half.Y) - math.abs(frame.LookVector.Y * half.Z)
end

function Review.measure(builder, poseData, clip, rig, handle, captureFloor)
	assert(RunService:IsStudio() and RunService:IsRunning() and game.PlaceId == 0 and game.GameId == 0)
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
	local animator = rig:FindFirstChildOfClass("Humanoid"):FindFirstChildOfClass("Animator")
	local animation = Instance.new("Animation")
	animation.AnimationId = tostring(Provider:RegisterKeyframeSequence(sequence))
	local track = animator:LoadAnimation(animation)
	track.Looped = false
	local counts, listeners = {}, {}
	for _, marker in ipairs(order) do
		listeners[#listeners + 1] = track:GetMarkerReachedSignal(marker):Connect(function()
			counts[marker] = (counts[marker] or 0) + 1
		end)
	end

	local targets, previousQuery = {}, {}
	for _, part in ipairs(rig:GetDescendants()) do
		if part:IsA("MeshPart") and not part:FindFirstAncestorOfClass("Tool")
			and not part.Name:find("RightHand", 1, true) and not part:FindFirstChildWhichIsA("Bone", true) then
			targets[#targets + 1] = part
			previousQuery[part] = part.CanQuery
			part.CanQuery = true
		end
	end
	local options = OverlapParams.new()
	options.FilterType = Enum.RaycastFilterType.Include
	options.FilterDescendantsInstances = targets

	local report = {counts = counts, samples = 0, contactSamples = 0, minFootY = math.huge,
		maxGripJointError = 0, contacted = {}, minFootYBefore = math.min(lowY(rig.RightFoot), lowY(rig.LeftFoot))}
	if captureFloor then
		report.floorTrace = {}
	end
	local grip = rig.RightHand:FindFirstChild("RightGrip")
	assert(grip and grip.Part1 == handle)
	track:Play(0, 1, 1)
	local deadline = os.clock() + clip.duration + 0.15
	while os.clock() < deadline do
		RunService.Heartbeat:Wait()
		if track.IsPlaying and track.TimePosition > 0 then
			report.samples += 1
			local footY = math.min(lowY(rig.RightFoot), lowY(rig.LeftFoot))
			report.minFootY = math.min(report.minFootY, footY)
			if captureFloor then
				table.insert(report.floorTrace, { t = track.TimePosition, y = footY })
			end
			local touching = workspace:GetPartsInPart(handle, options)
			if #touching > 0 then
				report.contactSamples += 1
				for _, part in ipairs(touching) do
					report.contacted[part.Name] = (report.contacted[part.Name] or 0) + 1
				end
			end
			local distance = ((grip.Part0.CFrame * grip.C0).Position - (grip.Part1.CFrame * grip.C1).Position).Magnitude
			report.maxGripJointError = math.max(report.maxGripJointError, distance)
		end
	end
	for part, canQuery in pairs(previousQuery) do
		part.CanQuery = canQuery
	end
	for _, listener in ipairs(listeners) do
		listener:Disconnect()
	end
	track:Stop(0)
	track:Destroy()
	animation:Destroy()
	sequence:Destroy()
	assert(report.samples > 0, "No native animation samples collected")
	return report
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
 local clone=table.clone(clip)
 clone.keyframes={}
 for i, key in clip.keyframes do
  local t=math.clamp(math.min(key.time,clip.duration-key.time)/0.3,0,1)
  local weight=t*t*(3-2*t)
  local k=table.clone(key)
  k.poses=table.clone(key.poses)
  if k.poses.RightUpperArm then
   k.poses.RightUpperArm=table.clone(k.poses.RightUpperArm)
   k.poses.RightUpperArm.rz=(k.poses.RightUpperArm.rz or 0)+shoulderRoll*weight
  end
  if k.poses.RightHand then
   k.poses.RightHand=table.clone(k.poses.RightHand)
   k.poses.RightHand.rx=(k.poses.RightHand.rx or 0)+wristPitch*weight
  end
  clone.keyframes[i]=k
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
