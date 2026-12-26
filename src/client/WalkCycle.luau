--[[
	Eldoria - the playing tracks of the stock Animate script (client presentation only, reads only). Used by EldoriaStrafe
	(walk cycle) and EldoriaLibraryMovement (walk cycle direction, tracks that are not Animate's movement).
	Animate keeps its animations as StringValue folders with Animation children. A replicated track need not keep the name of
	its Animation, so tracks of other players are found by the asset id.
]]

local WalkCycle = {}

local CYCLES = { walk = "WalkAnim", run = "RunAnim" } -- the animations of the walk cycle in the stock Animate script
-- What Animate plays by itself while a character stands, moves or holds a Tool. Everything else is somebody's action.
local MOVEMENT_SETS = { "idle", "walk", "run", "jump", "fall", "toolnone" }

local function assetId(animation)
	return string.match(animation.AnimationId, "%d+$")
end

local function playing(humanoid)
	local animator = humanoid:FindFirstChildOfClass("Animator")
	return if animator then animator:GetPlayingAnimationTracks() else {}
end

-- The playing walk and run tracks, by name and by asset id.
function WalkCycle.tracks(character, humanoid)
	local animate = character:FindFirstChild("Animate")
	local wanted = {}
	for set, name in pairs(CYCLES) do
		wanted[name] = true
		local folder = animate and animate:FindFirstChild(set)
		local animation = folder and folder:FindFirstChild(name)
		local id = animation and assetId(animation)
		if id then
			wanted[id] = true
		end
	end
	local tracks = {}
	for _, track in ipairs(playing(humanoid)) do
		local animation = track.Animation
		if animation and (wanted[animation.Name] or wanted[assetId(animation) or ""]) then
			table.insert(tracks, track)
		end
	end
	return tracks
end

-- True while the walk cycle really plays backward (EldoriaStrafe turns it on the owner's client; the speed replicates).
function WalkCycle.reversed(character, humanoid)
	for _, track in ipairs(WalkCycle.tracks(character, humanoid)) do
		if track.Speed < 0 then
			return true
		end
	end
	return false
end

-- True while a track plays whose asset id is not one of Animate's movement animations (emote, authored attack, climbing).
-- Without an Animate script nothing is known, so every track counts.
function WalkCycle.foreign(character, humanoid)
	local tracks = playing(humanoid)
	if #tracks == 0 then
		return false
	end
	local allowed = {}
	local animate = character:FindFirstChild("Animate")
	for _, set in ipairs(MOVEMENT_SETS) do
		local folder = animate and animate:FindFirstChild(set)
		for _, animation in ipairs(if folder then folder:GetChildren() else {}) do
			local id = animation:IsA("Animation") and assetId(animation)
			if id then
				allowed[id] = true
			end
		end
	end
	for _, track in ipairs(tracks) do
		local id = track.Animation and assetId(track.Animation)
		if not (id and allowed[id]) then
			return true
		end
	end
	return false
end

return WalkCycle
