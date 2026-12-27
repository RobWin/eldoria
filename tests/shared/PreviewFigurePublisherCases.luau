--!strict
-- Tests for the server publisher of the uploaded race-selection figure, on Lune's Roblox Instances with a fake
-- asset loader. No Studio run: InsertService, replication to clients and the look are NOT covered.
-- Subject: { rules, roblox, loadPublisher() -> module }.
type Case = { name: string, run: (any) -> () }

local cases: { Case } = {}
local function add(name: string, run: (any) -> ())
	table.insert(cases, { name = name, run = run })
end

-- Raw asset as LoadAsset returns it: Model > Model > "<part>_Node" Models, each with one MeshPart (plus junk).
local function rawAsset(ctx: any, mutate: ((any, { any }) -> ())?): any
	local roblox = ctx.roblox
	local asset = roblox.Instance.new("Model")
	local inner = roblox.Instance.new("Model")
	inner.Name = "robelior test"
	inner.Parent = asset
	local parts = {}
	for i, name in ctx.rules.PART_NAMES do
		local node = roblox.Instance.new("Model")
		node.Name = name .. "_Node"
		node.Parent = inner
		local part = roblox.Instance.new("MeshPart")
		part.Name = name
		part.Size = roblox.Vector3.new(1, 2, 1)
		part.CFrame = roblox.CFrame.new(0.5, i - 1, 0)
		part.Color = roblox.Color3.new(0.5, 0.5, 0.5)
		part.Anchored = false
		part.CanCollide = true
		part.Parent = node
		table.insert(parts, part)
	end
	if mutate then
		mutate(asset, parts)
	end
	return asset
end

local function run(ctx: any, asset: any?, loader: ((number) -> any)?): (any, { string }, { number })
	local roblox = ctx.roblox
	local parent = roblox.Instance.new("Folder")
	local warnings: { string } = {}
	local requested: { number } = {}
	local publisher = ctx.loadPublisher()
	publisher.start({
		rules = ctx.rules,
		parent = parent,
		spawn = function(f: () -> ())
			f()
		end,
		warn = function(message: string)
			table.insert(warnings, message)
		end,
		loadAsset = function(id: number): any
			table.insert(requested, id)
			if loader then
				return loader(id)
			end
			return asset
		end,
	})
	return parent, warnings, requested
end

local function height(model: any): number
	local lo, hi = math.huge, -math.huge
	for _, part in model:GetChildren() do
		lo = math.min(lo, part.CFrame.Position.Y - part.Size.Y / 2)
		hi = math.max(hi, part.CFrame.Position.Y + part.Size.Y / 2)
	end
	return hi - lo
end

local function published(parent: any): any
	local folder = parent:FindFirstChild("EldoriaPreviewFigures")
	assert(folder, "folder exists at once")
	return folder:FindFirstChild("Human")
end

add("success: a clean Model of 15 white anchored MeshParts at the target height", function(ctx)
	local asset = rawAsset(ctx, function(root, parts)
		local script = ctx.roblox.Instance.new("Script")
		script.Parent = root
		local inner = ctx.roblox.Instance.new("Script")
		inner.Parent = parts[1]
		ctx.roblox.Instance.new("Decal").Parent = parts[2]
	end)
	local parent, warnings, requested = run(ctx, asset)
	assert(#warnings == 0, "no warning: " .. table.concat(warnings, "; "))
	assert(requested[1] == 138255623344970, "asset id requested")
	local model = published(parent)
	assert(model and model:IsA("Model"), "Human model published")
	assert(model:GetAttribute("Race") == "Human", "Race attribute")
	local children = model:GetChildren()
	assert(#children == 15, "15 children: " .. #children)
	for _, child in children do
		assert(child:IsA("MeshPart"), child.Name .. " is a MeshPart")
		assert(#child:GetChildren() == 0, child.Name .. " has no children (scripts, decals)")
		assert(child.Color == ctx.roblox.Color3.new(1, 1, 1), child.Name .. " white")
		assert(
			child.Anchored and not child.CanCollide and not child.CanTouch and not child.CanQuery,
			child.Name .. " flags"
		)
	end
	assert(model:FindFirstChildWhichIsA("LuaSourceContainer", true) == nil, "no scripts anywhere")
	assert(math.abs(height(model) - 6.3262) < 1e-4, "height " .. height(model))
	local lowest = math.huge
	for _, child in children do
		lowest = math.min(lowest, child.CFrame.Position.Y - child.Size.Y / 2)
	end
	assert(math.abs(lowest) < 1e-4, "feet on y = 0")
	assert(not pcall(function()
		return asset.Name
	end), "raw asset destroyed")
end)

add("the folder exists before the load finishes and the model is parented only when complete", function(ctx)
	local roblox = ctx.roblox
	local parent = roblox.Instance.new("Folder")
	local pending: any = nil
	local publisher = ctx.loadPublisher()
	publisher.start({
		rules = ctx.rules,
		parent = parent,
		spawn = function(f: () -> ())
			pending = f -- the background thread has not run yet
		end,
		warn = function() end,
		loadAsset = function()
			return rawAsset(ctx)
		end,
	})
	local folder = parent:FindFirstChild("EldoriaPreviewFigures")
	assert(folder and #folder:GetChildren() == 0, "empty folder at once")
	pending()
	assert(#folder:GetChildren() == 1, "model after the load")
end)

add("load failure only warns and publishes nothing", function(ctx)
	local parent, warnings = run(ctx, nil, function()
		return nil
	end)
	assert(published(parent) == nil, "nothing published")
	assert(#warnings == 1, "one warning")
	local erroring, errWarnings = run(ctx, nil, function()
		error("boom")
	end)
	assert(published(erroring) == nil and #errWarnings == 1, "an error is caught")
end)

add("a missing part, a duplicate, a non-mesh part or an extra mesh publishes nothing", function(ctx)
	local variants: { [string]: (any, { any }) -> () } = {
		missing = function(_, parts)
			parts[4]:Destroy()
		end,
		duplicate = function(_, parts)
			local copy = parts[1]:Clone()
			copy.Parent = parts[2].Parent
		end,
		notMesh = function(_, parts)
			local plain = ctx.roblox.Instance.new("Part")
			plain.Name = parts[5].Name
			parts[5]:Destroy()
			plain.Parent = ctx.roblox.Instance.new("Model")
			plain.Parent.Parent = parts[6].Parent.Parent
		end,
		extra = function(_, parts)
			local extra = ctx.roblox.Instance.new("MeshPart")
			extra.Name = "Sword"
			extra.Parent = parts[1].Parent
		end,
	}
	for name, mutate in variants do
		local parent, warnings = run(ctx, rawAsset(ctx, mutate))
		assert(published(parent) == nil, name .. ": nothing published")
		assert(#warnings == 1, name .. ": one warning")
	end
end)

add("a bad size (flat figure, huge figure) publishes nothing", function(ctx)
	local function sized(factor: number)
		return rawAsset(ctx, function(_, parts)
			for _, part in parts do
				part.Size = part.Size * factor
				part.CFrame = ctx.roblox.CFrame.new(part.CFrame.Position * factor)
			end
		end)
	end
	for _, factor in { 1e-6, 1e6 } do
		local parent, warnings = run(ctx, sized(factor))
		assert(published(parent) == nil, "factor " .. factor .. ": nothing published")
		assert(#warnings == 1, "factor " .. factor .. ": one warning")
	end
end)

add("a second start reuses the folder and replaces the old model", function(ctx)
	local parent = ctx.roblox.Instance.new("Folder")
	for _ = 1, 2 do
		ctx.loadPublisher().start({
			rules = ctx.rules,
			parent = parent,
			spawn = function(f: () -> ())
				f()
			end,
			warn = function() end,
			loadAsset = function()
				return rawAsset(ctx)
			end,
		})
	end
	local folders = 0
	for _, child in parent:GetChildren() do
		if child.Name == "EldoriaPreviewFigures" then
			folders += 1
			assert(#child:GetChildren() == 1, "one Human model")
		end
	end
	assert(folders == 1, "one folder")
end)

return cases
