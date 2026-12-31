-- Studio-only native checks for a locally registered action clip.
local RunService = game:GetService("RunService")
local Provider = game:GetService("KeyframeSequenceProvider")

local Review = {}

local function lowY(part)
	local frame, half = part.CFrame, part.Size / 2
	return frame.Position.Y - math.abs(frame.RightVector.Y * half.X)
		- math.abs(frame.UpVector.Y * half.Y) - math.abs(frame.LookVector.Y * half.Z)
end

function Review.measure(builder, poseData, clip, rig, handle)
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
	local grip = rig.RightHand:FindFirstChild("RightGrip")
	assert(grip and grip.Part1 == handle)
	track:Play(0, 1, 1)
	local deadline = os.clock() + clip.duration + 0.15
	while os.clock() < deadline do
		RunService.Heartbeat:Wait()
		if track.IsPlaying and track.TimePosition > 0 then
			report.samples += 1
			report.minFootY = math.min(report.minFootY, lowY(rig.RightFoot), lowY(rig.LeftFoot))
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

return Review
