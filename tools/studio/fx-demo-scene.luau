--[[
	Eldoria - FX kit demo scene (Studio command bar / execute_luau, DISPOSABLE PLACE ONLY, NOT shipped).
	Builds a test scene for the client FX kit (docs/FX-KIT.md) under workspace.EldoriaFxDemo plus terrain, and turns the
	underwater switch on (workspace attribute EldoriaFxUnderwater = true). It refuses to run unless game.PlaceId == 0
	(an unsaved/scratch place). It clears ALL terrain of the place. Nothing is saved, uploaded or published.

	USE: Rojo-sync the branch code into the scratch place, run this in Edit mode, then press Play (the kit is a client
	script and only runs in a playtest). Run fx-measure.luau in the client command bar while playing.

	LAYOUT (all coordinates in studs, ground top at y = 0, markers face -Z unless noted):
	  Fire        z = -40, x = -60 (Small), -40 (Medium), -20 (Large)      FireAnchor_S_01 / _M_01 / _L_01
	  Smoke       z = -70, x = -60, -40, -20 (S, M, L)                      SmokeAnchor_S_01 / _M_01 / _L_01
	  Waterfall   cliff at (-60, 12, 40), marker in front of it            WaterfallAnchor_Demo  (10 wide, 24 high)
	  River       backing slab (0, 0.5, 40), flows toward -Z               RiverAnchor_Demo      (10 wide, 50 long)
	  LavaSurface basalt slab (40, 0.5, 40)                                 LavaAnchor_Demo       (26 x 26)
	  LavaFall    cliff at (80, 12, 40), marker in front of it             LavaFallAnchor_Demo   (8 wide, 24 high)
	  Pool        terrain, centre (60, -8, 0), 40 x 40 studs, bottom y = -16, water surface y = -1 (15 studs deep)

	FIXED BANK CAMERA POSITIONS (position -> look at), eye height 5 studs:
	  1 fire row     (-40, 5, -8)   -> (-40, 3, -40)
	  2 smoke row    (-40, 8, -40)  -> (-40, 8, -70)
	  3 waterfall    (-60, 5, 12)   -> (-60, 12, 38)
	  4 river bank   (-14, 5, 40)   -> (0, 1, 40)      and a head-on view (0, 5, 70) -> (0, 1, 40)
	  5 lava surface (40, 6, 8)     -> (40, 1, 40)
	  6 lava fall    (80, 5, 12)    -> (80, 12, 38)
	  7 pool surface (38, 4, 0)     -> (60, -1, 0)
	  8 pool dive    (60, -8, 0)    -> (66, -8, 0)     (set EldoriaFxUnderwater first; walk or fly into the pool)
	Beams, flicker and the underwater blend only show in a playtest, from the client.
	Status: the same scene was run in a disposable local place (playtest) for the FX kit.
]]

if game.PlaceId ~= 0 then
	error("[fx-demo-scene] refusing to run: game.PlaceId ~= 0 (disposable, unsaved place only)")
end

local CollectionService = game:GetService("CollectionService")
local TAG = "EldoriaFx"

local old = workspace:FindFirstChild("EldoriaFxDemo")
if old then
	old:Destroy()
end
local root = Instance.new("Folder")
root.Name = "EldoriaFxDemo"
root.Parent = workspace

-- Ground and pool (terrain) -----------------------------------------------------------------------------------
local terrain = workspace.Terrain
terrain:Clear()
-- Smooth terrain renders about 2 studs above a filled block edge here, so the block ends at y = -2 (surface ~0).
terrain:FillBlock(CFrame.new(0, -12, 0), Vector3.new(400, 20, 400), Enum.Material.Grass)
terrain:FillBlock(CFrame.new(60, -10, 0), Vector3.new(40, 20, 40), Enum.Material.Air) -- carve the pool
terrain:FillBlock(CFrame.new(60, -11, 0), Vector3.new(40, 16, 40), Enum.Material.Water) -- water below the rim

-- Helpers ------------------------------------------------------------------------------------------------------
local function backing(
	name: string,
	cframe: CFrame,
	size: Vector3,
	color: Color3,
	material: Enum.Material
): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.Size = size
	part.CFrame = cframe
	part.Color = color
	part.Material = material
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Parent = root
	return part
end

-- An FX marker: invisible, non-colliding, tagged. fxSize is optional (Small | Medium | Large).
local function marker(name: string, cframe: CFrame, size: Vector3, fxSize: string?): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Transparency = 1
	part.Size = size
	part.CFrame = cframe
	if fxSize then
		part:SetAttribute("FxSize", fxSize)
	end
	CollectionService:AddTag(part, TAG)
	part.Parent = root
	return part
end

-- Fire and smoke in three sizes --------------------------------------------------------------------------------
local SIZES = { { "S", "Small", -60 }, { "M", "Medium", -40 }, { "L", "Large", -20 } }
for _, entry in ipairs(SIZES) do
	local letter, word, x = entry[1], entry[2], entry[3]
	backing(
		"FirePit_" .. letter,
		CFrame.new(x, 0.25, -40),
		Vector3.new(4, 0.5, 4),
		Color3.fromRGB(60, 55, 50),
		Enum.Material.Slate
	)
	marker("FireAnchor_" .. letter .. "_01", CFrame.new(x, 1, -40), Vector3.new(1, 1, 1), word)
	marker("SmokeAnchor_" .. letter .. "_01", CFrame.new(x, 2, -70), Vector3.new(1, 1, 1), word)
end

-- Waterfall: plain cliff plus a marker 0.1 stud in front of it (the kit only draws the sheet) ----------------------
backing(
	"WaterfallCliff",
	CFrame.new(-60, 12, 40),
	Vector3.new(24, 24, 4),
	Color3.fromRGB(95, 90, 85),
	Enum.Material.Rock
)
marker("WaterfallAnchor_Demo", CFrame.new(-60, 12, 37.9), Vector3.new(10, 24, 0.5), nil)
backing(
	"WaterfallBasin",
	CFrame.new(-60, 0.2, 31),
	Vector3.new(16, 0.4, 14),
	Color3.fromRGB(70, 90, 95),
	Enum.Material.Slate
)

-- River on a slab: the ribbon lies on the top face and flows along the marker's LookVector (-Z) ----------------------
backing(
	"RiverBed",
	CFrame.new(0, 0.5, 40),
	Vector3.new(14, 1, 56),
	Color3.fromRGB(60, 75, 80),
	Enum.Material.Slate
)
marker("RiverAnchor_Demo", CFrame.new(0, 1.1, 40), Vector3.new(10, 0.2, 50), nil)

-- Lava surface on basalt -----------------------------------------------------------------------------------------
backing(
	"LavaBed",
	CFrame.new(40, 0.5, 40),
	Vector3.new(30, 1, 30),
	Color3.fromRGB(30, 28, 28),
	Enum.Material.Basalt
)
marker("LavaAnchor_Demo", CFrame.new(40, 1.1, 40), Vector3.new(26, 0.2, 26), nil)

-- Lava fall -------------------------------------------------------------------------------------------------------
backing(
	"LavaFallCliff",
	CFrame.new(80, 12, 40),
	Vector3.new(20, 24, 4),
	Color3.fromRGB(35, 30, 30),
	Enum.Material.Basalt
)
marker("LavaFallAnchor_Demo", CFrame.new(80, 12, 37.9), Vector3.new(8, 24, 0.5), nil)
backing(
	"LavaFallBasin",
	CFrame.new(80, 0.2, 31),
	Vector3.new(14, 0.4, 14),
	Color3.fromRGB(30, 28, 28),
	Enum.Material.Basalt
)

-- Spawn point near the fire row and the underwater switch (client reads this attribute) ----------------------------------
local spawn = Instance.new("SpawnLocation")
spawn.Name = "DemoSpawn"
spawn.Anchored = true
spawn.Size = Vector3.new(6, 1, 6)
spawn.CFrame = CFrame.new(-40, 0.5, -8)
spawn.Parent = root

workspace:SetAttribute("EldoriaFxUnderwater", true)
print(
	"[fx-demo-scene] built under workspace.EldoriaFxDemo; EldoriaFxUnderwater = true. Press Play to see the effects."
)
