--[[
	Eldoria - FX kit measurement (CLIENT command bar snippet during a playtest, NOT shipped).
	Reports the average and the worst Heartbeat frame time over SECONDS and how many instances the FX kit has under
	workspace.EldoriaFxLocal (parts, particle emitters, point lights, beams, enabled emitters and the summed emitter rate).
	Run it from the client command bar after Play (use the Client view of the Test tab), once with the camera at a
	fixed bank position of fx-demo-scene.luau and once with the camera far away, and note both for docs/FX-KIT.md.
	Studio caps frames at the display rate, so compare the numbers between runs, not against a target FPS.
	Status: not run as a file; an equivalent snippet was used for the figures in docs/FX-KIT.md.
]]

local SECONDS = 10

local RunService = game:GetService("RunService")

local function countFx()
	local folder = workspace:FindFirstChild("EldoriaFxLocal")
	local counts = { parts = 0, emitters = 0, enabledEmitters = 0, rateSum = 0, lights = 0, beams = 0 }
	if folder == nil then
		return counts, false
	end
	for _, item in ipairs(folder:GetDescendants()) do
		if item:IsA("BasePart") then
			counts.parts += 1
		elseif item:IsA("ParticleEmitter") then
			counts.emitters += 1
			if item.Enabled then
				counts.enabledEmitters += 1
				counts.rateSum += item.Rate
			end
		elseif item:IsA("PointLight") then
			counts.lights += 1
		elseif item:IsA("Beam") then
			counts.beams += 1
		end
	end
	return counts, true
end

local before, present = countFx()
local frames, total, worst = 0, 0, 0
local connection
connection = RunService.Heartbeat:Connect(function(dt)
	frames += 1
	total += dt
	if dt > worst then
		worst = dt
	end
end)
task.wait(SECONDS)
connection:Disconnect()

local after = countFx()
local average = if frames > 0 then total / frames else 0
print(
	string.format(
		"[fx-measure] %d frames in %ds: average %.2f ms (%.1f fps), worst %.2f ms",
		frames,
		SECONDS,
		average * 1000,
		if average > 0 then 1 / average else 0,
		worst * 1000
	)
)
print(string.format("[fx-measure] folder present: %s", tostring(present)))
for _, label in ipairs({ "before", "after" }) do
	local counts = if label == "before" then before else after
	print(
		string.format(
			"[fx-measure] %s: parts %d, emitters %d (enabled %d, summed rate %.1f), lights %d, beams %d",
			label,
			counts.parts,
			counts.emitters,
			counts.enabledEmitters,
			counts.rateSum,
			counts.lights,
			counts.beams
		)
	)
end
return { frames = frames, averageMs = average * 1000, worstMs = worst * 1000, counts = after }
