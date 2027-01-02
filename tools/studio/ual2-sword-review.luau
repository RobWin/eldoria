-- Studio playtest helper for the unpublished Sword A candidate in #628.
local RunService = game:GetService("RunService")
local KeyframeSequenceProvider = game:GetService("KeyframeSequenceProvider")

local Review = {}

-- Same mapping as #441. Reuse an alias already emitted by the builder.
local aliases = {
	TrailStart = "TrailOn",
	HitStart = "Hit",
	HitEnd = "TrailOff",
	TrailEnd = "TrailOff",
	ComboWindowOpen = "TrailOff",
	ComboWindowClose = "End",
	RecoveryEnd = "End",
}

function Review.build(builder, clip)
	assert(clip.id == "proof.ual2SwordRegularA", "[Sword A] Expected the generated Sword A proof")
	local source = clip.markers
	assert(
		0 < source.TrailOn and source.TrailOn < source.Hit and source.Hit < source.TrailOff
			and source.TrailOff < source.End and source.End == clip.duration,
		"[Sword A] Invalid marker order"
	)

	local sequence = builder.buildSequence(clip)
	local expected = table.clone(source)
	local frames = sequence:GetKeyframes()
	for alias, legacy in pairs(aliases) do
		expected[alias] = source[legacy]
		for _, frame in ipairs(frames) do
			if math.abs(frame.Time - expected[alias]) < 0.00001 and not frame:FindFirstChild(alias) then
				local marker = Instance.new("KeyframeMarker")
				marker.Name = alias
				marker.Parent = frame
			end
		end
	end

	local seen = {}
	for _, frame in ipairs(frames) do
		for _, marker in ipairs(frame:GetMarkers()) do
			local time = expected[marker.Name]
			assert(time and math.abs(time - frame.Time) < 0.00001 and not seen[marker.Name],
				"[Sword A] Unexpected, mistimed or duplicate marker " .. marker.Name)
			seen[marker.Name] = true
		end
	end
	for name in pairs(expected) do
		assert(seen[name], "[Sword A] Missing sequence marker " .. name)
	end
	return sequence, expected
end

function Review.play(builder, clip, rig)
	assert(RunService:IsStudio() and RunService:IsRunning() and game.PlaceId == 0 and game.GameId == 0,
		"[Sword A] Run in a never-published Studio playtest")
	assert(rig:IsDescendantOf(workspace), "[Sword A] Rig must be in Workspace")
	local humanoid = rig:FindFirstChildOfClass("Humanoid")
	assert(humanoid and humanoid.RigType == Enum.HumanoidRigType.R15, "[Sword A] R15 rig required")
	local animator = humanoid:FindFirstChildOfClass("Animator")
	assert(animator, "[Sword A] Rig needs an existing Animator")

	local sequence, expected = Review.build(builder, clip)
	local animation = Instance.new("Animation")
	animation.AnimationId = tostring(KeyframeSequenceProvider:RegisterKeyframeSequence(sequence))
	local track = animator:LoadAnimation(animation)
	local counts = {}
	local connections = {}
	local checked = false
	local function finish(stopped)
		if checked then
			return
		end
		checked = true
		for _, connection in ipairs(connections) do
			connection:Disconnect()
		end
		local passed = stopped
		for name in pairs(expected) do
			if counts[name] ~= 1 then
				warn("[Sword A] Marker", name, "expected 1, got", counts[name] or 0)
				passed = false
			end
		end
		if not stopped then
			track:Stop(0)
		end
		track:Destroy()
		animation:Destroy()
		sequence:Destroy()
		print("[Sword A] Playback marker result", if passed then "PASS" else "FAIL")
	end
	for name, time in pairs(expected) do
		table.insert(connections, track:GetMarkerReachedSignal(name):Connect(function()
			counts[name] = (counts[name] or 0) + 1
			print("[Sword A] Marker", name, "authored", time, "observed", track.TimePosition)
		end))
	end
	table.insert(connections, track.Stopped:Connect(function()
		task.defer(finish, true)
	end))
	track:Play(0.05, 1, 1)
	task.delay(clip.duration + 5, finish, false)
	return track
end

return Review
