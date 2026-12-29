--!strict
-- Shows one mouth of a character that has exchangeable ones (parts with the attribute Mouth, src/server/MouthLibrary.luau).
-- Local to this client. A character without them, or without that shape, keeps the mouth at rest.
local MouthView = {}

function MouthView.show(character: any?, shape: string)
	local layers = character and character:FindFirstChild("CharacterKitLayers")
	if not layers then
		return
	end
	local mouths: { [string]: any } = {}
	for _, part in layers:GetChildren() do
		local name = part:GetAttribute("Mouth")
		if name ~= nil then
			mouths[name] = part
		end
	end
	if mouths.rest == nil then
		return
	end
	local wanted = if mouths[shape] ~= nil then shape else "rest"
	for name, part in mouths do
		part.Transparency = if name == wanted then 0 else 1
	end
end

return MouthView
