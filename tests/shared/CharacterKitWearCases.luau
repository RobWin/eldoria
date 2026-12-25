--!strict
-- Tests for src/server/CharacterKitWear.luau on Lune's Roblox Instances with a fake ApplyMesh and Destroying
-- (no engine: real ApplyMesh, joints, welds and HipHeight stay Studio UNVERIFIED).
-- Subject: { wear, kit, roblox }.
type Case = { name: string, run: (any) -> () }

local function expect(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local JOINTS = {
	{ "Neck", "UpperTorso", "Head" },
	{ "Waist", "LowerTorso", "UpperTorso" },
	{ "Root", "HumanoidRootPart", "LowerTorso" },
}
for _, side in { "Left", "Right" } do
	table.insert(JOINTS, { side .. "Shoulder", "UpperTorso", side .. "UpperArm" })
	table.insert(JOINTS, { side .. "Elbow", side .. "UpperArm", side .. "LowerArm" })
	table.insert(JOINTS, { side .. "Wrist", side .. "LowerArm", side .. "Hand" })
	table.insert(JOINTS, { side .. "Hip", "LowerTorso", side .. "UpperLeg" })
	table.insert(JOINTS, { side .. "Knee", side .. "UpperLeg", side .. "LowerLeg" })
	table.insert(JOINTS, { side .. "Ankle", side .. "LowerLeg", side .. "Foot" })
end

-- An R15 character with one attachment per plan attachment (rotated, so a lost rotation shows) and Motor6Ds.
local function character(rb: any, plan: any): any
	local Instance, Vector3, CFrame = rb.Instance, rb.Vector3, rb.CFrame
	local turned = CFrame.new(0.1, 0.2, 0.3) * CFrame.Angles(-math.pi / 2, 0, 0)
	local model = Instance.new("Model")
	local function part(name: string, size: any): any
		local p = Instance.new("MeshPart")
		p.Name = name
		p.Size = size
		p.MeshId = "rbxassetid://1"
		p.TextureID = "rbxassetid://2"
		p.Color = rb.Color3.fromRGB(10, 20, 30)
		local surface = Instance.new("SurfaceAppearance")
		surface.Name = "OriginalSurface"
		surface.Parent = p
		p.Parent = model
		return p
	end
	local function attach(host: any, name: string)
		local a = Instance.new("Attachment")
		a.Name = name
		a.CFrame = turned
		a.Parent = host
	end
	local root = part("HumanoidRootPart", Vector3.new(2, 2, 1))
	local rootJoint = Instance.new("Attachment")
	rootJoint.Name = "RootRigAttachment"
	rootJoint.CFrame = CFrame.new(0, -1, 0) * CFrame.Angles(-math.pi / 2, 0, 0)
	rootJoint.Parent = root
	for name, planned in plan.parts do
		local p = part(name, Vector3.new(1, 1, 1))
		for attachment in planned.attachments do
			attach(p, attachment)
		end
	end
	for _, joint in JOINTS do
		local motor = Instance.new("Motor6D")
		motor.Name = joint[1]
		motor.Part0 = model:FindFirstChild(joint[2])
		motor.Part1 = model:FindFirstChild(joint[3])
		motor.C0 = turned
		motor.C1 = turned
		motor.Parent = model:FindFirstChild(joint[3])
	end
	local face = Instance.new("Decal")
	face.Name = "face"
	face.Parent = model:FindFirstChild("Head")
	local humanoid = Instance.new("Humanoid")
	humanoid.HipHeight = 2
	humanoid.AutomaticScalingEnabled = true
	humanoid.Parent = model
	return model
end

local function library(rb: any, plans: { any }): any
	local folder = rb.Instance.new("Folder")
	folder:SetAttribute("ReviewStatus", "Approved")
	local function add(key: string)
		if folder:FindFirstChild(key) == nil then
			local mesh = rb.Instance.new("MeshPart")
			mesh.Name = key
			mesh.MeshId = "mesh:" .. key
			mesh.Color = rb.Color3.new(1, 1, 1)
			mesh.Anchored = true
			local surface = rb.Instance.new("SurfaceAppearance")
			surface.Name = "surface:" .. key
			surface.Parent = mesh
			mesh.Parent = folder
		end
	end
	for _, plan in plans do
		for _, part in plan.parts do
			add(part.key)
		end
		for _, layer in plan.layers do
			add(layer.key)
		end
	end
	return folder
end

-- deps whose ApplyMesh fails at call number failAt (and later ones when failOn is set).
local function fakeDeps(failAt: number?, alwaysAfter: boolean?): any
	local deps: any = { calls = 0, destroying = {}, disconnected = 0 }
	function deps.applyMesh(target: any, source: any)
		deps.calls += 1
		if failAt ~= nil and (deps.calls == failAt or (alwaysAfter and deps.calls > failAt)) then
			error("ApplyMesh refused")
		end
		target.MeshId = source.MeshId
	end
	function deps.onDestroying(_model: any, callback: () -> ()): any
		table.insert(deps.destroying, callback)
		return {
			Disconnect = function()
				deps.disconnected += 1
			end,
		}
	end
	return deps
end

-- Lune turns -0 into 0 when a rotation is written back: compare rounded numbers.
local function frame(cframe: any): string
	local out = {}
	for _, v in { cframe:GetComponents() } do
		table.insert(out, string.format("%.4f", v + 0))
	end
	return table.concat(out, " ")
end

-- Everything a kit may change, as text.
local function fingerprint(model: any): string
	local lines = {}
	for _, d in model:GetDescendants() do
		local line = d.ClassName .. " " .. d.Name .. " in " .. d.Parent.Name
		if d:IsA("MeshPart") then
			line ..= table.concat({
				"",
				d.MeshId,
				d.TextureID,
				tostring(d.Size),
				tostring(d.Color),
				tostring(d.Material),
				tostring(d.Transparency),
			}, " | ")
		elseif d:IsA("Attachment") then
			line ..= " " .. frame(d.CFrame)
		elseif d:IsA("Motor6D") then
			line ..= " " .. frame(d.C0) .. " " .. frame(d.C1)
		elseif d:IsA("Humanoid") then
			line ..= " " .. tostring(d.HipHeight) .. " " .. tostring(d.AutomaticScalingEnabled)
		end
		table.insert(lines, line)
	end
	table.sort(lines)
	return table.concat(lines, "\n")
end

local function planOf(subject: any, id: string): any
	local plan, reason = subject.kit.plan(subject.kit.preset(id))
	assert(plan, reason)
	return plan
end

local function close(a: any, b: any): boolean
	return math.abs(a.X - b[1]) < 1e-4 and math.abs(a.Y - b[2]) < 1e-4 and math.abs(a.Z - b[3]) < 1e-4
end

local function same(a: any, b: any): boolean
	local x, y = { a:GetComponents() }, { b:GetComponents() }
	for i, v in x do
		if math.abs(v - y[i]) > 1e-4 then
			return false
		end
	end
	return true
end

-- A figure plan (hidden body, one Skin_* layer per part with its own frame) and its template, whose skins carry
-- a weld to the template's own part, as FigureLibrary builds them.
local function figure(rb: any, kitPlan: any): (any, any)
	local Instance, Vector3, CFrame = rb.Instance, rb.Vector3, rb.CFrame
	local plan = { hipHeight = kitPlan.hipHeight, hideBody = true, parts = {}, layers = {} }
	local template = Instance.new("Model")
	template:SetAttribute("ReviewStatus", "Approved")
	for name, planned in kitPlan.parts do
		plan.parts[name] = { size = planned.size, attachments = planned.attachments }
		local body = Instance.new("Part")
		body.Name = name
		body.Parent = template
		local attachments: { [string]: any } = table.clone(planned.attachments)
		if name == "RightHand" then
			attachments.RightGripAttachment = { 0, -0.2, 0 }
		end
		plan.parts[name].attachments = attachments
		for attachmentName, at in attachments do
			local attachment = Instance.new("Attachment")
			attachment.Name = attachmentName
			local turn = if attachmentName == "RightGripAttachment"
				then CFrame.Angles(-math.pi / 2, 0, 0)
				else CFrame.Angles(0, 0.3, 0)
			attachment.CFrame = CFrame.new(at[1], at[2], at[3]) * turn
			attachment.Parent = body
		end
		local skin = Instance.new("MeshPart")
		skin.Name = "Skin_" .. name
		skin.MeshId = "mesh:Skin_" .. name
		skin.Size = Vector3.new(1, 1, 1)
		skin.Parent = template
		local weld = Instance.new("Weld")
		weld.Name = "SkinWeld"
		weld.Part0 = body
		weld.Part1 = skin
		weld.Parent = skin
		table.insert(plan.layers, {
			part = name,
			key = skin.Name,
			size = { 0.5, 0.6, 0.7 },
			frame = CFrame.new(0.1, 0.2, 0.3) * CFrame.Angles(0, math.pi, 0),
		})
	end
	local root = Instance.new("Part")
	root.Name = "HumanoidRootPart"
	root.Parent = template
	local rootAttachment = Instance.new("Attachment")
	rootAttachment.Name = "RootRigAttachment"
	rootAttachment.CFrame = CFrame.new(0, -0.9, 0) * CFrame.Angles(0, 0.2, 0)
	rootAttachment.Parent = root
	return plan, template
end

local function gripped(rb: any, model: any): any
	if model.RightHand:FindFirstChild("RightGripAttachment") == nil then
		local grip = rb.Instance.new("Attachment")
		grip.Name = "RightGripAttachment"
		grip.CFrame = rb.CFrame.Angles(0, 1, 0)
		grip.Parent = model.RightHand
	end
	return model
end

local cases: { Case } = {
	{
		name = "CharacterKitWear: a hidden-body plan leaves meshes and looks alone, welds frames, and restores",
		run = function(subject)
			local plan, template = figure(subject.roblox, planOf(subject, "human-hero"))
			local model, deps = character(subject.roblox, planOf(subject, "human-hero")), fakeDeps()
			local before = fingerprint(model)
			local ok, reason = subject.wear.wear(model, plan, template, deps)
			expect(ok, tostring(reason))
			expect(deps.calls == 0, "no ApplyMesh")
			for name, planned in plan.parts do
				local part = model:FindFirstChild(name)
				expect(part.Transparency == 1 and close(part.Size, planned.size), name .. " hidden and sized")
				expect(
					part.MeshId == "rbxassetid://1" and part.TextureID == "rbxassetid://2",
					name .. " mesh"
				)
				expect(part:FindFirstChild("OriginalSurface"), name .. " surface kept")
			end
			local layers = model:FindFirstChild("CharacterKitLayers"):GetChildren()
			expect(#layers == #plan.layers, "layer count")
			for i, layer in plan.layers do
				local part = layers[i]
				local host = model:FindFirstChild(layer.part)
				expect(part:FindFirstChild("SkinWeld") == nil, "the template weld is gone")
				local welds = 0
				for _, child in part:GetChildren() do
					if child:IsA("JointInstance") then
						welds += 1
						expect(child.Part0 == host and child.Part1 == part, "weld on the character")
						expect(same(child.C0, layer.frame), "frame is the weld offset")
					end
				end
				expect(welds == 1, "one weld")
				expect(same(part.CFrame, host.CFrame * layer.frame), "placed by the frame")
			end
			local restored, err = subject.wear.restore(model, deps)
			expect(restored, tostring(err))
			expect(deps.calls == 0, "restore does not apply meshes")
			expect(fingerprint(model) == before, "original, transparency included")
		end,
	},
	{
		name = "CharacterKitWear: a hidden-body wear that fails half way rolls back",
		run = function(subject)
			local plan, template = figure(subject.roblox, planOf(subject, "human-hero"))
			plan.layers[#plan.layers].size = { "bad" }
			local model, deps = character(subject.roblox, planOf(subject, "human-hero")), fakeDeps()
			local before = fingerprint(model)
			local ok, reason = subject.wear.wear(model, plan, template, deps)
			expect(not ok and not string.find(reason, "rollback incomplete", 1, true), tostring(reason))
			expect(fingerprint(model) == before, "rolled back")
			expect(not subject.wear.restore(model, deps), "nothing recorded")
		end,
	},
	{
		name = "CharacterKitWear: a figure plan takes the template's attachment and joint rotations; restore undoes them",
		run = function(subject)
			local rb = subject.roblox
			local kitPlan = planOf(subject, "human-hero")
			local plan, template = figure(rb, kitPlan)
			local model, deps = gripped(rb, character(rb, kitPlan)), fakeDeps()
			local before = fingerprint(model)
			local rootPosition = model.HumanoidRootPart.RootRigAttachment.CFrame.Position
			local c0Position = model.LowerTorso.Root.C0.Position
			local ok, reason = subject.wear.wear(model, plan, template, deps)
			expect(ok, tostring(reason))
			local function of(part: string, name: string): any
				return template:FindFirstChild(part):FindFirstChild(name).CFrame
			end
			for name, planned in plan.parts do
				for attachment in planned.attachments do
					local got = model:FindFirstChild(name):FindFirstChild(attachment).CFrame
					expect(same(got, of(name, attachment)), name .. "." .. attachment)
				end
			end
			expect(
				same(model.RightHand.RightGripAttachment.CFrame, of("RightHand", "RightGripAttachment")),
				"grip"
			)
			local turn = of("HumanoidRootPart", "RootRigAttachment").Rotation
			local root = rb.CFrame.new(rootPosition) * turn
			expect(same(model.HumanoidRootPart.RootRigAttachment.CFrame, root), "root attachment")
			for _, joint in JOINTS do
				local motor = model:FindFirstChild(joint[3]):FindFirstChild(joint[1])
				local name = joint[1] .. "RigAttachment"
				local c0 = if joint[1] == "Root" then rb.CFrame.new(c0Position) * turn else of(joint[2], name)
				local c1 = of(joint[3], name)
				expect(same(motor.C0, c0) and same(motor.C1, c1), joint[1] .. " C0/C1")
				expect(
					same(
						motor.Part0.CFrame * motor.C0 * motor.C1:Inverse(),
						motor.Part0.CFrame * c0 * c1:Inverse()
					),
					joint[1]
				)
			end
			local restored, err = subject.wear.restore(model, deps)
			expect(restored, tostring(err))
			expect(fingerprint(model) == before, "original, root attachment included")
		end,
	},
	{
		name = "CharacterKitWear: a figure template without an attachment changes nothing",
		run = function(subject)
			local kitPlan = planOf(subject, "human-hero")
			for _, gone in
				{ { "HumanoidRootPart", "RootRigAttachment" }, { "RightHand", "RightGripAttachment" } }
			do
				local plan, template = figure(subject.roblox, kitPlan)
				template:FindFirstChild(gone[1]):FindFirstChild(gone[2]):Destroy()
				local model, deps = character(subject.roblox, kitPlan), fakeDeps()
				local before = fingerprint(model)
				local ok, reason = subject.wear.wear(model, plan, template, deps)
				expect(not ok and string.find(reason, gone[1] .. "." .. gone[2], 1, true), tostring(reason))
				expect(fingerprint(model) == before and #deps.destroying == 0, "untouched")
			end
		end,
	},
	{
		name = "CharacterKitWear: wear sets meshes, sizes, joints, layers and hip height; restore undoes all",
		run = function(subject)
			local plan = planOf(subject, "human-hero")
			local model, folder, deps =
				character(subject.roblox, plan), library(subject.roblox, { plan }), fakeDeps()
			local before = fingerprint(model)
			local ok, reason = subject.wear.wear(model, plan, folder, deps)
			expect(ok, tostring(reason))
			for name, planned in plan.parts do
				local part = model:FindFirstChild(name)
				expect(part.MeshId == "mesh:" .. planned.key, name .. " mesh")
				expect(close(part.Size, planned.size), name .. " size")
				local surfaces = 0
				for _, child in part:GetChildren() do
					surfaces += if child:IsA("SurfaceAppearance") then 1 else 0
				end
				expect(surfaces == 1, name .. " has one SurfaceAppearance")
				expect(
					part:FindFirstChild("surface:" .. planned.key) ~= nil,
					name .. " surface of the library"
				)
				expect(
					folder:FindFirstChild(planned.key):FindFirstChildOfClass("SurfaceAppearance"),
					"copied"
				)
				expect(
					part.Color == subject.roblox.Color3.new(1, 1, 1) and part.TextureID == "",
					name .. " look"
				)
				for attachment, at in planned.attachments do
					local cframe = part:FindFirstChild(attachment).CFrame
					expect(close(cframe.Position, at), attachment .. " position")
					expect(math.abs(cframe.UpVector.Y) < 1e-4, attachment .. " keeps its rotation")
				end
			end
			for _, joint in JOINTS do
				local motor = model:FindFirstChild(joint[3]):FindFirstChild(joint[1])
				local name = joint[1] .. "RigAttachment"
				expect(close(motor.C1.Position, plan.parts[joint[3]].attachments[name]), joint[1] .. " C1")
				if joint[1] == "Root" then
					expect(math.abs(motor.C0.Position.X - 0.1) < 1e-4, "root part side is untouched")
				else
					expect(
						close(motor.C0.Position, plan.parts[joint[2]].attachments[name]),
						joint[1] .. " C0"
					)
				end
				expect(math.abs(motor.C1.UpVector.Y) < 1e-4, joint[1] .. " keeps its rotation")
			end
			local humanoid = model:FindFirstChildOfClass("Humanoid")
			expect(math.abs(humanoid.HipHeight - plan.hipHeight) < 1e-4, "hip height")
			expect(humanoid.AutomaticScalingEnabled == false, "scaling off")
			expect(model.Head:FindFirstChildOfClass("Decal") == nil, "face hidden")
			local layers = model:FindFirstChild("CharacterKitLayers")
			expect(layers:HasTag("EldoriaKitLayers"), "tagged folder")
			local parts = layers:GetChildren()
			expect(#parts == #plan.layers, "layer count")
			for i, layer in plan.layers do
				local part = parts[i]
				local weld = part:FindFirstChild("KitWeld")
				expect(part.Name == layer.key and close(part.Size, layer.size), "layer " .. layer.key)
				expect(part.Massless and not part.Anchored, "layer physics")
				expect(not (part.CanCollide or part.CanTouch or part.CanQuery), "layer is not hit")
				expect(weld.Part0 == model:FindFirstChild(layer.part) and weld.Part1 == part, "weld parts")
				expect(close(weld.C0.Position, layer.offset), "weld offset")
			end
			local restored, err = subject.wear.restore(model, deps)
			expect(restored, tostring(err))
			expect(fingerprint(model) == before, "restore returns the original")
			expect(deps.disconnected == 1, "connection closed")
			expect(subject.wear.restore(model, deps) == false, "nothing left to restore")
		end,
	},
	{
		name = "CharacterKitWear: hip height follows a root part whose joint is not at its bottom",
		run = function(subject)
			local plan = planOf(subject, "human-hero")
			local model = character(subject.roblox, plan)
			model.HumanoidRootPart.Size = subject.roblox.Vector3.new(2, 3, 1)
			local deps = fakeDeps()
			expect(subject.wear.wear(model, plan, library(subject.roblox, { plan }), deps), "wear")
			local humanoid = model:FindFirstChildOfClass("Humanoid")
			expect(math.abs(humanoid.HipHeight - (plan.hipHeight - 0.5)) < 1e-4, "half a stud lower")
			subject.wear.restore(model, deps)
		end,
	},
	{
		name = "CharacterKitWear: reapply replaces the layers and restore still returns the original",
		run = function(subject)
			local first, second = planOf(subject, "human-hero"), planOf(subject, "orc-chieftain")
			local model = character(subject.roblox, first)
			local folder, deps = library(subject.roblox, { first, second }), fakeDeps()
			local before = fingerprint(model)
			expect(subject.wear.wear(model, first, folder, deps), "first")
			expect(subject.wear.wear(model, second, folder, deps), "second")
			local folders = 0
			for _, child in model:GetChildren() do
				folders += if child.Name == "CharacterKitLayers" then 1 else 0
			end
			expect(folders == 1, "one layer folder")
			expect(#model.CharacterKitLayers:GetChildren() == #second.layers, "layers of the second kit")
			expect(model.Head.MeshId == "mesh:" .. second.parts.Head.key, "mesh of the second kit")
			expect(#deps.destroying == 1, "one Destroying connection")
			expect(subject.wear.restore(model, deps), "restore")
			expect(fingerprint(model) == before, "original body, not the first kit")
		end,
	},
	{
		name = "CharacterKitWear: a failure at any ApplyMesh rolls back, fresh and over an existing kit",
		run = function(subject)
			local first, second = planOf(subject, "human-hero"), planOf(subject, "orc-hero")
			local folder = library(subject.roblox, { first, second })
			for failAt = 1, 15 do
				local model = character(subject.roblox, first)
				local bare = fingerprint(model)
				local ok, reason = subject.wear.wear(model, first, folder, fakeDeps(failAt))
				expect(not ok and string.find(reason, "ApplyMesh refused", 1, true), "reported")
				expect(not string.find(reason, "rollback incomplete", 1, true), "rollback complete")
				expect(fingerprint(model) == bare, "bare body back after call " .. failAt)
				expect(not subject.wear.restore(model, fakeDeps()), "no kit recorded")

				local deps = fakeDeps()
				expect(subject.wear.wear(model, first, folder, deps), "first kit")
				local dressed = fingerprint(model)
				expect(not subject.wear.wear(model, second, folder, fakeDeps(failAt)), "second kit fails")
				expect(fingerprint(model) == dressed, "first kit back after call " .. failAt)
				expect(subject.wear.restore(model, deps) and fingerprint(model) == bare, "then the original")
			end
		end,
	},
	{
		name = "CharacterKitWear: a failing rollback is reported and a failed restore can be repeated",
		run = function(subject)
			local plan = planOf(subject, "human-hero")
			local folder = library(subject.roblox, { plan })
			local model = character(subject.roblox, plan)
			local before = fingerprint(model)
			local ok, reason = subject.wear.wear(model, plan, folder, fakeDeps(3, true))
			expect(not ok and string.find(reason, "rollback incomplete", 1, true), tostring(reason))
			expect(fingerprint(model) ~= before, "left half dressed")
			local restored, err = subject.wear.restore(model, fakeDeps())
			expect(restored, tostring(err))
			expect(fingerprint(model) == before, "restore after the failed rollback")

			model = character(subject.roblox, plan)
			local deps = fakeDeps(3, true)
			expect(not subject.wear.wear(model, plan, folder, deps), "first wear fails")
			expect(#deps.destroying == 1, "watched although it failed")
			expect(subject.wear.wear(model, plan, folder, deps) == false, "fails again")
			expect(subject.wear.wear(model, plan, folder, fakeDeps()), "wear again")
			expect(subject.wear.restore(model, fakeDeps()), "restore after wearing again")
			expect(fingerprint(model) == before, "the first snapshot was kept")
			expect(deps.disconnected == 1, "one connection, closed")

			model = character(subject.roblox, plan)
			expect(subject.wear.wear(model, plan, folder, fakeDeps()), "wear")
			expect(not subject.wear.restore(model, fakeDeps(1)), "restore fails")
			expect(subject.wear.restore(model, fakeDeps()), "second try")
			expect(fingerprint(model) == before, "original")
		end,
	},
	{
		name = "CharacterKitWear: missing parts, joints, meshes or approval change nothing",
		run = function(subject)
			local plan = planOf(subject, "human-hero")
			local edits: { { any } } = {
				{
					"not approved",
					function(_model, folder)
						folder:SetAttribute("ReviewStatus", "Draft")
					end,
				},
				{
					"is not in the library",
					function(_model, folder)
						folder:FindFirstChild(plan.layers[#plan.layers].key):Destroy()
					end,
				},
				{
					"is not a MeshPart",
					function(model)
						model.LeftFoot:Destroy()
					end,
				},
				{
					"has no LeftAnkleRigAttachment",
					function(model)
						model.LeftFoot.LeftAnkleRigAttachment:Destroy()
					end,
				},
				{
					"no Humanoid",
					function(model)
						model:FindFirstChildOfClass("Humanoid"):Destroy()
					end,
				},
			}
			for _, edit in edits do
				local model, folder = character(subject.roblox, plan), library(subject.roblox, { plan })
				edit[2](model, folder)
				local before, deps = fingerprint(model), fakeDeps()
				local ok, reason = subject.wear.wear(model, plan, folder, deps)
				expect(not ok and string.find(reason, edit[1], 1, true), edit[1] .. ": " .. tostring(reason))
				expect(deps.calls == 0 and fingerprint(model) == before, edit[1] .. ": untouched")
			end
			local ok = subject.wear.wear(character(subject.roblox, plan), plan, nil, fakeDeps())
			expect(ok == false, "no library")
		end,
	},
	{
		name = "CharacterKitWear: restore works without a Destroying connection",
		run = function(subject)
			local plan = planOf(subject, "human-hero")
			local folder = library(subject.roblox, { plan })
			local model, deps = character(subject.roblox, plan), fakeDeps(3, true)
			local before = fingerprint(model)
			function deps.onDestroying(): any
				error("no signal")
			end
			expect(not subject.wear.wear(model, plan, folder, deps), "wear fails")
			local ok, reason = subject.wear.restore(model, fakeDeps())
			expect(ok and fingerprint(model) == before, tostring(reason))

			-- A later wear connects after all.
			expect(not subject.wear.wear(model, plan, folder, deps), "wear fails")
			local good = fakeDeps()
			expect(subject.wear.wear(model, plan, folder, good) and #good.destroying == 1, "connected")
			expect(subject.wear.restore(model, good) and good.disconnected == 1, "and closed")
			expect(fingerprint(model) == before, "original")
		end,
	},
	{
		name = "CharacterKitWear: a clone of a dressed character can be dressed and restored",
		run = function(subject)
			local first, second = planOf(subject, "human-hero"), planOf(subject, "orc-hero")
			local folder = library(subject.roblox, { first, second })
			local source = character(subject.roblox, first)
			expect(subject.wear.wear(source, first, folder, fakeDeps()), "dress the source")
			for _, failFirst in { false, true } do
				local clone, bare = source:Clone(), source:Clone()
				bare:FindFirstChild("CharacterKitLayers"):Destroy()
				local dressed, before = fingerprint(clone), fingerprint(bare)
				expect(not subject.wear.wear(clone, second, folder, fakeDeps(3)), "refused")
				expect(fingerprint(clone) == dressed, "rollback keeps the cloned layers")
				if failFirst then
					expect(
						not subject.wear.wear(clone, second, folder, fakeDeps(3, true)),
						"incomplete rollback"
					)
				end
				expect(subject.wear.wear(clone, second, folder, fakeDeps()), "wear")
				local ok, reason = subject.wear.restore(clone, fakeDeps())
				expect(ok, tostring(reason))
				expect(fingerprint(clone) == before, "cloned body without the old layers")
			end
			expect(subject.wear.restore(source, fakeDeps()), "source")
		end,
	},
	{
		name = "CharacterKitWear: release disconnects and forgets without changing the model",
		run = function(subject)
			local plan = planOf(subject, "human-hero")
			local model, deps = character(subject.roblox, plan), fakeDeps()
			subject.wear.release(model) -- not worn: nothing happens
			expect(subject.wear.wear(model, plan, library(subject.roblox, { plan }), deps), "wear")
			local dressed = fingerprint(model)
			subject.wear.release(model)
			expect(deps.disconnected == 1 and fingerprint(model) == dressed, "only disconnected")
			local ok, reason = subject.wear.restore(model, deps)
			expect(not ok and reason == "no kit worn", "forgotten")
		end,
	},
	{
		name = "CharacterKitWear: a destroyed character is forgotten",
		run = function(subject)
			local plan = planOf(subject, "human-hero")
			local model, deps = character(subject.roblox, plan), fakeDeps()
			expect(subject.wear.wear(model, plan, library(subject.roblox, { plan }), deps), "wear")
			deps.destroying[1]()
			local ok, reason = subject.wear.restore(model, deps)
			expect(not ok and reason == "no kit worn", "snapshot dropped")
		end,
	},
	{
		name = "CharacterKitWear: a look sets the texture of its layer; without a usable one the layer is untextured",
		run = function(subject)
			local plan = planOf(subject, "human-knight-dame")
			local function dressed(value: string?, className: string?): (string?, { string })
				local model, folder = character(subject.roblox, plan), library(subject.roblox, { plan })
				for _, source in folder:GetChildren() do
					source.TextureID = "rbxassetid://9"
				end
				if value ~= nil then
					local looks = subject.roblox.Instance.new("Folder")
					looks.Name = "Looks"
					looks.Parent = folder
					local look = subject.roblox.Instance.new(className or "StringValue")
					look.Name = "steel_new"
					if className == nil then
						look.Value = value
					end
					look.Parent = looks
				end
				local before, deps = fingerprint(folder), fakeDeps()
				local bare = fingerprint(model)
				local ok, reason, warnings = subject.wear.wear(model, plan, folder, deps)
				expect(ok, tostring(reason))
				expect(fingerprint(folder) == before, "library untouched")
				local texture: string?
				for i, part in model.CharacterKitLayers:GetChildren() do
					local surface = part:FindFirstChildOfClass("SurfaceAppearance")
					if plan.layers[i].look ~= nil then
						expect(surface == nil, "a look layer has no SurfaceAppearance")
						expect(texture == nil or texture == part.TextureID, "one texture for the whole set")
						texture = part.TextureID
					else
						expect(surface ~= nil and part.TextureID == "rbxassetid://9", "others keep theirs")
					end
				end
				expect(subject.wear.restore(model, deps) and fingerprint(model) == bare, "restored")
				return texture, warnings
			end
			local texture, warnings = dressed("rbxassetid://123")
			expect(texture == "rbxassetid://123" and #warnings == 0, "look texture")
			for _, value in
				{ false, "", "123", "rbxassetid://", "rbxassetid://0", "rbxassetid://12x" } :: { any }
			do
				local plain, why = dressed(if value == false then nil else value)
				expect(plain == "", "untextured for " .. tostring(value))
				expect(#why == 1 and string.find(why[1], "steel_new", 1, true), "warned")
			end
			local wrong, why = dressed("", "Folder")
			expect(wrong == "" and #why == 1, "not a StringValue")
		end,
	},
	{
		name = "CharacterKitWear: dressNpc picks an enemy by race, filter and seed, passes warnings on",
		run = function(subject)
			local recipe = subject.kit.enemy("orc", 5, { role = "raider" })
			local plan = subject.kit.plan(recipe)
			local model, deps = character(subject.roblox, plan), fakeDeps()
			deps.kit = subject.kit
			function deps.libraryFor(name: string): any
				deps.folder = name
				return library(subject.roblox, { plan })
			end
			local ok, reason = subject.wear.dressNpc(model, "Orc", { role = "raider" }, 5, deps)
			expect(ok, tostring(reason))
			expect(deps.folder == "Orc", "folder Orc")
			expect(model.Head.MeshId == "mesh:" .. plan.parts.Head.key, "preset of the seed")
			local bad, why = subject.wear.dressNpc(model, "Orc", { role = "berserker" }, 5, deps)
			expect(not bad and string.find(why, "berserker", 1, true), "only the hero has this role")
			subject.wear.restore(model, deps)

			local filter = { faction = "knight", weaponClass = "axe" }
			plan = subject.kit.plan(subject.kit.enemy("human", 1, filter))
			local knight = character(subject.roblox, plan)
			local fine, _, warnings = subject.wear.dressNpc(knight, "Human", filter, 1, deps)
			expect(fine and #warnings == 1, "no Looks folder: dressed with a warning")
			subject.wear.restore(knight, deps)
		end,
	},
}

return cases
