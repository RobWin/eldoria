--!strict
-- Tests for the server publisher of the uploaded race-selection figure, on Lune's Roblox Instances with a fake
-- asset loader. No Studio run: InsertService, replication to clients and the look are NOT covered.
-- Subject: { rules, roblox, loadPublisher() -> module }.
type Case = { name: string, run: (any) -> () }

local cases: { Case } = {}
local function add(name: string, run: (any) -> ())
	table.insert(cases, { name = name, run = run })
end

-- Unscaled (0.28 import) v2 layout, feet/head values measured from the live asset: feet on y = 0, head top at
-- 6.3262 * 0.28. Everything else sits between them. Values: { x, y, z, sizeX, sizeY, sizeZ }.
local V2_HEIGHT = 6.3262 * 0.28
local function layout(name: string, index: number): { number }
	if name == "LeftFoot" then
		return { -0.163, 0.083, -0.056, 0.2, 0.166, 0.2 }
	elseif name == "RightFoot" then
		return { 0.163, 0.083, -0.056, 0.2, 0.166, 0.2 }
	elseif name == "Head" then
		return { 0, 1.468, 0.013, 0.4, V2_HEIGHT - (1.468 - (V2_HEIGHT - 1.468)), 0.4 }
	end
	return { 0, 0.2 + index * 0.05, -0.056, 0.2, 0.2, 0.2 }
end

type RawOptions = { factor: number?, rotate: boolean?, split: boolean?, mutate: ((any, { any }) -> ())? }

-- Raw asset as LoadAsset returns it: Model > Model > "<part>_Node" Models, each with one MeshPart (plus junk).
-- factor scales the whole figure (1 / 0.28 imitates an import at scale 1), rotate turns it 180 degrees about Y,
-- split adds "Head__2" on top of the head (the figure then is 6.3797 studs high after the import factor).
local function rawAsset(ctx: any, mutate: ((any, { any }) -> ())?, options: RawOptions?): any
	local roblox = ctx.roblox
	local opts: RawOptions = options or {}
	local factor = opts.factor or 1
	local turn = if opts.rotate then roblox.CFrame.Angles(0, math.pi, 0) else roblox.CFrame.new()
	local asset = roblox.Instance.new("Model")
	local inner = roblox.Instance.new("Model")
	inner.Name = "robelior test"
	inner.Parent = asset
	local parts = {}
	local function addPart(name: string, row: { number })
		local node = roblox.Instance.new("Model")
		node.Name = name .. "_Node"
		node.Parent = inner
		local part = roblox.Instance.new("MeshPart")
		part.Name = name
		part.Size = roblox.Vector3.new(row[4], row[5], row[6]) * factor
		part.CFrame = turn * roblox.CFrame.new(row[1] * factor, row[2] * factor, row[3] * factor)
		part.Color = roblox.Color3.new(0.5, 0.5, 0.5)
		part.Anchored = false
		part.CanCollide = true
		part.Parent = node
		table.insert(parts, part)
	end
	for i, name in ctx.rules.PART_NAMES do
		addPart(name, layout(name, i))
	end
	if opts.split then
		local top = V2_HEIGHT * 6.3797 / 6.3262
		addPart("Head__2", { 0, top - 0.05, 0.013, 0.2, 0.1, 0.2 })
	end
	if opts.mutate then
		opts.mutate(asset, parts)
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
	assert(model:GetAttribute("PartCount") == 15, "PartCount attribute")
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
	assert(math.abs(height(model) - 6.3262) < 1e-3, "height " .. height(model))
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

local function partNamed(model: any, name: string): any
	local part = model:FindFirstChild(name)
	assert(part, name .. " published")
	return part
end

add("v2 fake is not rotated and ends at 6.3262, pivot at half the measured height", function(ctx)
	local parent, warnings = run(ctx, rawAsset(ctx))
	assert(#warnings == 0, table.concat(warnings, "; "))
	local model = published(parent)
	assert(math.abs(height(model) - 6.3262) < 1e-3, "height " .. height(model))
	assert(
		partNamed(model, "LeftFoot").CFrame.Position.X < partNamed(model, "RightFoot").CFrame.Position.X,
		"not rotated"
	)
	assert(math.abs(model.WorldPivot.Position.Y - height(model) / 2) < 1e-6, "pivot from measured height")
end)

add("v3-shaped fake with Head__2 publishes 16 parts, PartCount 16, height 6.3797", function(ctx)
	local parent, warnings = run(ctx, rawAsset(ctx, nil, { split = true }))
	assert(#warnings == 0, table.concat(warnings, "; "))
	local model = published(parent)
	assert(#model:GetChildren() == 16, "16 children")
	assert(model:GetAttribute("PartCount") == 16, "PartCount")
	assert(model:FindFirstChild("Head__2"), "split kept")
	assert(math.abs(height(model) - 6.3797) < 1e-3, "height " .. height(model))
end)

add("import factor 1 (scale 1 import) lands on the same height", function(ctx)
	local parent, warnings = run(ctx, rawAsset(ctx, nil, { factor = 1 / 0.28 }))
	assert(#warnings == 0, table.concat(warnings, "; "))
	assert(math.abs(height(published(parent)) - 6.3262) < 1e-3, "height")
end)

add("a figure facing away is turned 180 degrees about Y", function(ctx)
	local parent, warnings = run(ctx, rawAsset(ctx, nil, { rotate = true }))
	assert(#warnings == 0, table.concat(warnings, "; "))
	local model = published(parent)
	local left, right = partNamed(model, "LeftFoot"), partNamed(model, "RightFoot")
	assert(left.CFrame.Position.X < right.CFrame.Position.X, "feet in the front order")
	local reference = published((run(ctx, rawAsset(ctx))))
	for _, name in ctx.rules.PART_NAMES do
		local a, b = partNamed(model, name), partNamed(reference, name)
		assert(
			(a.CFrame.Position - b.CFrame.Position).Magnitude < 1e-3,
			name .. " position matches the unrotated import"
		)
		assert(a.CFrame.LookVector:Dot(b.CFrame.LookVector) > 0.999, name .. " orientation turned back")
	end
end)

add(
	"bad split names, duplicate split, split without base, lying and sideways figures publish nothing",
	function(ctx)
		local function withExtra(name: string)
			return rawAsset(ctx, function(_, parts)
				local extra = ctx.roblox.Instance.new("MeshPart")
				extra.Name = name
				extra.Parent = parts[1].Parent
			end)
		end
		local variants: { [string]: any } = {
			splitOne = withExtra("Head__1"),
			splitFive = withExtra("Head__5"),
			splitWord = withExtra("Head__x"),
			splitOnUnknown = withExtra("Hat__2"),
			duplicateSplit = rawAsset(ctx, function(_, parts)
				local one = ctx.roblox.Instance.new("MeshPart")
				one.Name = "Head__2"
				one.Parent = parts[1].Parent
				local two = one:Clone()
				two.Parent = parts[1].Parent
			end, { split = false }),
			splitWithoutBase = rawAsset(ctx, function(_, parts)
				parts[1].Name = "Head__2"
			end),
			lying = rawAsset(ctx, function(_, parts)
				-- Head level with the feet: the figure lies down.
				parts[1].CFrame =
					ctx.roblox.CFrame.new(parts[1].CFrame.Position.X, 0.083, parts[1].CFrame.Position.Z)
			end),
			sideways = rawAsset(ctx, function(_, parts)
				for _, part in parts do
					if part.Name == "LeftFoot" or part.Name == "RightFoot" then
						part.CFrame = ctx.roblox.CFrame.new(0, part.CFrame.Position.Y, part.CFrame.Position.Z)
					end
				end
			end),
		}
		for name, asset in variants do
			local parent, warnings = run(ctx, asset)
			assert(published(parent) == nil, name .. ": nothing published")
			assert(#warnings == 1, name .. ": one warning")
		end
	end
)

return cases
