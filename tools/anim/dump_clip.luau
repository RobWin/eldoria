--!nocheck
-- Samples a generated clip module through the REAL consumer maths (PoseSample.keyframes + PoseSample.lerp) at 30 fps and
-- prints JSON: { id, duration, markers, frames = { { part = {rx, ry, rz, x, y, z}, ... }, ... } }. Used by preview.py.
-- Run: lune run tools/anim/dump_clip.luau src/shared/Eldoria/AnimationClips/HarvestChop.luau
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")
local serde = require("@lune/serde")

local function load(path: string): any
	return luau.load(fs.readFile(path), { debugName = path, injectGlobals = true })()
end

local PoseSample = load("src/shared/Eldoria/PoseSample.luau")
local clip = load(process.args[1])

local parts = {}
local seen = {}
for _, key in ipairs(clip.keyframes) do
	for part in pairs(key.poses) do
		if not seen[part] then
			seen[part] = true
			table.insert(parts, part)
		end
	end
end
table.sort(parts)

local frames = {}
local count = math.floor(clip.duration * clip.frameRate + 1e-9)
for i = 0, count do
	local samples = PoseSample.keyframes(clip.keyframes, parts, i / clip.frameRate)
	local frame = {}
	for _, s in ipairs(samples) do
		local p = PoseSample.lerp(s.from, s.to, s.alpha)
		frame[s.part] = { p.rx, p.ry, p.rz, p.x, p.y, p.z }
	end
	table.insert(frames, frame)
end
print(serde.encode("json", { id = clip.id, duration = clip.duration, markers = clip.markers, frameRate = clip.frameRate, frames = frames }))
