--!strict
-- Client presentation only: which spell effect textures have finished loading. A textured Beam whose image is still
-- loading renders as a solid square, so the rigs keep such beams invisible until isReady(id).
-- preload(ids) starts ONE non-blocking ContentProvider:PreloadAsync per id (never retried; a failed id stays not ready).
-- PreloadAsync needs instances with the content set (id strings report Failure), so temporary Decals carry the ids and
-- are destroyed afterwards, also on error. Nothing runs on require; nothing here yields in frame code.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local FxLogic = require(ReplicatedStorage:WaitForChild("Eldoria"):WaitForChild("FxLogic"))

local SpellFxTextures = {}

local started: { [string]: boolean } = {}
local ready: { [string]: boolean } = {}

function SpellFxTextures.preload(ids: { string })
	local fresh: { string } = {}
	for _, id in ipairs(ids) do
		if id ~= "" then
			local key = FxLogic.assetKey(id)
			if not started[key] then
				started[key] = true
				table.insert(fresh, id)
			end
		end
	end
	if #fresh == 0 then
		return
	end
	task.spawn(function()
		local temporary: { Instance } = {}
		pcall(function()
			local provider = game:GetService("ContentProvider")
			for _, id in ipairs(fresh) do
				local decal = Instance.new("Decal")
				decal.Texture = id
				table.insert(temporary, decal)
			end
			provider:PreloadAsync(temporary, function(contentId: string, status: Enum.AssetFetchStatus)
				if status.Name == "Success" then
					ready[FxLogic.assetKey(contentId)] = true
				end
			end)
		end)
		for _, decal in ipairs(temporary) do
			decal:Destroy()
		end
	end)
end

function SpellFxTextures.isReady(id: string): boolean
	return ready[FxLogic.assetKey(id)] == true
end

return SpellFxTextures
