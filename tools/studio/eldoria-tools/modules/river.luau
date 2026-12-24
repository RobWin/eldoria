--!strict
-- Modul "Fluss": a river of Roblox Terrain water carved along a clicked path.
-- This file also carries the code shared with lake.luau and valley.luau (field `shared`): parameter handling, noise,
-- center-line resampling, 4-stud column planning and the chunked voxel apply/remove with liquid.
-- Pure Luau (no Roblox globals): Terrain and region creation come in through `services`.
-- Existing water is never modified; a plan that would let water run out (containment) is refused before any write.
-- Removing tools out of order (e.g. an older levee under newer water) is not protected: remove the newest first.

local V = 4 -- voxel size in studs
local MAX_COLUMNS = 60000
local TOLERANCE = 0.04 -- occupancy tolerance when comparing for remove (engine stores 1/255 steps)
local BED_LAYER = 8 -- studs of solid below the bed surface of a carved bed
local LIQ_MIN = 0.002 -- any liquid at all counts as existing water (one engine step is 1/255)
local MAX_FILL = 40 -- most studs of fill a raised bed may need down to the existing ground
local GAP = 0.1 -- studs of missing wall tolerated between a water column and a neighbour
local CHANNELS = { "SolidMaterialIndex", "SolidOccupancy", "LiquidOccupancy" }

local S: any = {}
S.VOXEL = V
S.MAX_COLUMNS = MAX_COLUMNS
S.CHUNK_VOXELS = 200000 -- target voxels per read/write (the engine limit is 4,194,304 per region)

-- Base material slot indices (verified); custom slots 23-44 are never touched (SolidMaterial is not written).
S.MATERIALS = {
	Grass = 2,
	Slate = 3,
	Sand = 6,
	Rock = 8,
	Snow = 10,
	Sandstone = 11,
	Mud = 12,
	Basalt = 13,
	Ground = 14,
	LeafyGrass = 19,
	Limestone = 21,
}
S.MATERIAL_NAMES = {
	"Sand",
	"Mud",
	"Ground",
	"Grass",
	"LeafyGrass",
	"Rock",
	"Slate",
	"Sandstone",
	"Basalt",
	"Limestone",
	"Snow",
}

local function finite(n: any): boolean
	return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge
end
S.finite = finite

function S.num(key: string, label: string, default: number, min: number, max: number): any
	return { key = key, label = label, type = "number", default = default, min = min, max = max }
end

function S.materialParam(key: string, label: string, default: string): any
	return { key = key, label = label, type = "choice", default = default, options = S.MATERIAL_NAMES }
end

-- Missing or invalid values fall back to the default, numbers are clamped.
function S.resolve(defs: { any }, params: any): { [string]: any }
	local out = {}
	for _, d in defs do
		local v = if type(params) == "table" then params[d.key] else nil
		if d.type == "number" then
			if not finite(v) then
				v = d.default
			end
			if d.min ~= nil then
				v = math.max(v, d.min)
			end
			if d.max ~= nil then
				v = math.min(v, d.max)
			end
		elseif d.type == "boolean" then
			if type(v) ~= "boolean" then
				v = d.default
			end
		elseif d.options == nil or table.find(d.options, v) == nil then
			v = d.default
		end
		out[d.key] = v
	end
	out.seed = math.floor(out.seed or 0)
	return out
end

-- math.noise is 0 at integer coordinates and repeats every 256: always sample at non-integer coordinates with a
-- seed-derived fractional offset.
function S.noiser(seed: number): ((number, number) -> number, (number, number) -> number)
	local a = (seed * 0.6180339887 + 0.137) % 1 * 0.8 + 0.1
	local b = (seed * 0.7548776662 + 0.291) % 1 * 0.8 + 0.1
	local c = (seed * 0.5698402910 + 0.413) % 1 * 0.8 + 0.1
	local shift = seed * 1.37
	local function line(x: number, channel: number): number
		return math.noise(x + a + shift, b + channel * 3.7 + seed * 0.173, c + channel * 1.9)
	end
	local function plane(x: number, y: number): number
		return math.noise(x + a + shift, y + b, c)
	end
	return line, plane
end

local function fail(msg: string)
	error(msg, 0)
end
S.fail = fail

function S.tooMany(count: number)
	fail(
		string.format(
			"Zu viele Voxelspalten (%d, Maximum %d). Verkleinere Breite, Radius oder Länge.",
			count,
			MAX_COLUMNS
		)
	)
end

-- Reads {path = {{x, y, z}, ...}} and returns a de-duplicated list of {x, z}.
function S.readPath(input: any, what: string): { any }
	local path = if type(input) == "table" then input.path else nil
	if type(path) ~= "table" or #path < 2 then
		fail(what .. " braucht mindestens zwei Punkte (Pfad).")
	end
	local out: { any } = {}
	for i, pt in ipairs(path) do
		if type(pt) ~= "table" or not finite(pt.x) or not finite(pt.z) then
			fail(what .. ": Punkt " .. i .. " ist ungültig (x und z müssen Zahlen sein).")
		end
		local last = out[#out]
		if last == nil or (pt.x - last.x) ^ 2 + (pt.z - last.z) ^ 2 >= 1 then
			table.insert(out, { x = pt.x, z = pt.z })
		end
	end
	if #out < 2 then
		fail(what .. ": Die Punkte liegen übereinander, der Pfad hat keine Länge.")
	end
	return out
end

function S.readPoint(input: any, what: string): any
	local pt = if type(input) == "table" then input.point else nil
	if type(pt) ~= "table" or not finite(pt.x) or not finite(pt.z) then
		fail(what .. " braucht einen gültigen Punkt (x und z).")
	end
	return pt
end

-- Resamples the path at ~4 studs and bends it sideways with seeded noise (ends stay in place).
function S.centreLine(path: { any }, seed: number, wobble: number): { any }
	local cum = { 0 }
	for i = 2, #path do
		cum[i] = cum[i - 1] + math.sqrt((path[i].x - path[i - 1].x) ^ 2 + (path[i].z - path[i - 1].z) ^ 2)
	end
	local length = cum[#cum]
	if length < 8 then
		fail("Der Pfad ist zu kurz (mindestens 8 Studs).")
	end
	local count = math.max(2, math.floor(length / V + 0.5) + 1)
	local pts: { any } = {}
	local seg = 1
	for k = 0, count - 1 do
		local s = length * k / (count - 1)
		while seg < #path - 1 and cum[seg + 1] < s do
			seg += 1
		end
		local span = cum[seg + 1] - cum[seg]
		local t = if span > 0 then math.clamp((s - cum[seg]) / span, 0, 1) else 0
		pts[k + 1] = {
			x = path[seg].x + (path[seg + 1].x - path[seg].x) * t,
			z = path[seg].z + (path[seg + 1].z - path[seg].z) * t,
			s = s,
		}
	end
	if wobble > 0 then
		local line = S.noiser(seed)
		local moved = {}
		for k = 1, count do
			local a, b = pts[math.max(1, k - 1)], pts[math.min(count, k + 1)]
			local tx, tz = b.x - a.x, b.z - a.z
			local tl = math.sqrt(tx * tx + tz * tz)
			local p = pts[k]
			local taper = math.clamp(math.min(p.s, length - p.s) / 24, 0, 1)
			local off = wobble * taper * math.clamp(line(p.s / 70, 0) * 2, -1, 1)
			if tl > 0 then
				moved[k] = { x = p.x - tz / tl * off, z = p.z + tx / tl * off, s = p.s }
			else
				moved[k] = p
			end
		end
		pts = moved
	end
	return pts
end

function S.smooth(values: { number }, radius: number): { number }
	local out = {}
	for i = 1, #values do
		local sum, n = 0, 0
		for j = math.max(1, i - radius), math.min(#values, i + radius) do
			sum += values[j]
			n += 1
		end
		out[i] = sum / n
	end
	return out
end

local function cellKey(cx: number, cz: number): number
	return (cx + 1048576) * 2097152 + (cz + 1048576)
end
S.cellKey = cellKey

function S.groundAt(sampleHeight: any, cx: number, cz: number): number
	local g = sampleHeight(cx * V + V / 2, cz * V + V / 2)
	if not finite(g) then
		fail("Die Geländehöhe an einer Stelle ist ungültig.")
	end
	return g
end

-- For every cell within `reach` of the polyline: nearest segment index, parameter and distance (2D, cell centres).
-- Returns the entries sorted by cell key (deterministic).
function S.nearest(points: { any }, reach: number, maxCandidates: number): { any }
	local best: { [number]: any } = {}
	local count = 0
	local reach2 = reach * reach
	for i = 1, #points - 1 do
		local a, b = points[i], points[i + 1]
		local dx, dz = b.x - a.x, b.z - a.z
		local len2 = dx * dx + dz * dz
		local cx0, cx1 =
			math.floor((math.min(a.x, b.x) - reach) / V), math.floor((math.max(a.x, b.x) + reach) / V)
		local cz0, cz1 =
			math.floor((math.min(a.z, b.z) - reach) / V), math.floor((math.max(a.z, b.z) + reach) / V)
		for cx = cx0, cx1 do
			local px = cx * V + V / 2
			for cz = cz0, cz1 do
				local pz = cz * V + V / 2
				local t = if len2 > 0 then math.clamp(((px - a.x) * dx + (pz - a.z) * dz) / len2, 0, 1) else 0
				local ex, ez = px - (a.x + dx * t), pz - (a.z + dz * t)
				local d2 = ex * ex + ez * ez
				if d2 <= reach2 then
					local key = cellKey(cx, cz)
					local e = best[key]
					if e == nil then
						count += 1
						if count > maxCandidates then
							S.tooMany(count)
						end
						best[key] = { key = key, cx = cx, cz = cz, d2 = d2, i = i, t = t }
					elseif d2 < e.d2 then
						e.d2, e.i, e.t = d2, i, t
					end
				end
			end
		end
	end
	local list = {}
	for _, e in best do
		table.insert(list, e)
	end
	table.sort(list, function(p, q)
		return p.key < q.key
	end)
	return list
end

-- Bed height of a column outside the water body, `off` studs beyond the water edge.
-- High ground: a bank rises from the water line at `slope` and is cut where it meets the ground.
-- Low ground (below water + 1): a levee at water + 1 (width `leveeW`), then falling at `slope` down to the ground.
function S.outsideBed(off: number, water: number, slope: number, leveeW: number, ground: number): number
	if ground >= water + 1 then
		return math.min(ground, water + off * slope)
	end
	local crest = water + 1
	local levee = if off <= leveeW then crest else crest - (off - leveeW) * slope
	return math.max(ground, levee)
end

-- Collects the planned column when it changes anything.
function S.keep(list: { any }, cx: number, cz: number, bed: number, water: number?, ground: number)
	if water ~= nil or math.abs(bed - ground) > 0.25 then
		table.insert(list, { cx = cx, cz = cz, bed = bed, water = water, ground = ground })
	end
end

-- Footprint edge taper: `rem` = (reach - distance) * max(slope, 1). The bed may differ from the ground by at most
-- `rem` (dry columns in both directions, wet ones only upward), so the footprint ends without a cliff.
function S.taper(bed: number, ground: number, rem: number, wet: boolean): number
	bed = math.max(bed, ground - rem)
	if not wet then
		bed = math.min(bed, ground + rem)
	end
	return bed
end

function S.stats(columns: { any }): any
	local lo, hi, wMin, wMax = math.huge, -math.huge, math.huge, -math.huge
	for _, c in columns do
		lo = math.min(lo, c.bed)
		hi = math.max(hi, c.bed)
		if c.water ~= nil then
			wMin, wMax = math.min(wMin, c.water), math.max(wMax, c.water)
		end
	end
	return { bedMin = lo, bedMax = hi, waterMin = wMin, waterMax = wMax, count = #columns }
end

------------------------------------------------------------------------------------------------------------------------
-- Apply / remove
------------------------------------------------------------------------------------------------------------------------

local function quant(x: number): number
	return math.floor(x * 255 + 0.5) / 255
end

local function decode(chunk: any, key: number): (number, number, number)
	local rest = key - 1
	local per = chunk.ny * chunk.nz
	local i = rest // per
	rest -= i * per
	local j = rest // chunk.nz
	return i + 1, j + 1, rest - j * chunk.nz + 1
end

local function regionOf(services: any, c: any): any
	return services.makeRegion(
		c.minX,
		c.minY,
		c.minZ,
		c.minX + c.nx * V,
		c.minY + c.ny * V,
		c.minZ + c.nz * V
	)
end

-- Splits the columns into boxes of roughly S.CHUNK_VOXELS voxels (slabs along x, split along z when one column row is
-- already too big). The y range follows the real needs of the slab, with margin.
local function planBoxes(columns: { any }): { any }
	local target = S.CHUNK_VOXELS
	local stats: { [number]: any } = {}
	local cxs: { number } = {}
	for _, c in columns do
		-- a raised bed may need fill down to the real ground (up to MAX_FILL below the bed)
		local lo = if c.ring or c.bed < c.ground - 0.25
			then math.min(c.bed, c.ground)
			else c.bed - MAX_FILL - 4
		local hi = math.max(c.bed, c.ground, c.water or -math.huge)
		local st = stats[c.cx]
		if st == nil then
			stats[c.cx] = { czMin = c.cz, czMax = c.cz, lo = lo, hi = hi }
			table.insert(cxs, c.cx)
		else
			st.czMin, st.czMax = math.min(st.czMin, c.cz), math.max(st.czMax, c.cz)
			st.lo, st.hi = math.min(st.lo, lo), math.max(st.hi, hi)
		end
	end
	table.sort(cxs)
	local function yRange(lo: number, hi: number): (number, number)
		local y0 = math.floor((lo - 12) / V) * V
		local y1 = math.ceil((hi + 12) / V) * V
		return y0, (y1 - y0) // V
	end
	local boxes: { any } = {}
	local a = 1
	while a <= #cxs do
		local first = stats[cxs[a]]
		local czMin, czMax, lo, hi = first.czMin, first.czMax, first.lo, first.hi
		local b = a
		while b < #cxs do
			local st = stats[cxs[b + 1]]
			local nMin, nMax = math.min(czMin, st.czMin), math.max(czMax, st.czMax)
			local nLo, nHi = math.min(lo, st.lo), math.max(hi, st.hi)
			local _, ny = yRange(nLo, nHi)
			if (cxs[b + 1] - cxs[a] + 1) * (nMax - nMin + 1) * ny > target then
				break
			end
			czMin, czMax, lo, hi = nMin, nMax, nLo, nHi
			b += 1
		end
		local yLo, ny = yRange(lo, hi)
		local nx, nz = cxs[b] - cxs[a] + 1, czMax - czMin + 1
		if nx == 1 and nz * ny > target then
			local piece = math.max(1, target // ny)
			local z = czMin
			while z <= czMax do
				table.insert(
					boxes,
					{ cx0 = cxs[a], nx = 1, cz0 = z, nz = math.min(piece, czMax - z + 1), yLo = yLo, ny = ny }
				)
				z += piece
			end
		else
			table.insert(boxes, { cx0 = cxs[a], nx = nx, cz0 = czMin, nz = nz, yLo = yLo, ny = ny })
		end
		a = b + 1
	end
	return boxes
end

-- Restores every voxel of the record whose current value still equals what was written.
function S.restore(services: any, record: any): (number, number)
	local restored, kept = 0, 0
	for _, chunk in record.chunks do
		if #chunk.key > 0 then
			local data = services.Terrain:ReadVoxelChannels(regionOf(services, chunk), V, CHANNELS)
			local mat, occ, liq = data.SolidMaterialIndex, data.SolidOccupancy, data.LiquidOccupancy
			local any = false
			for n, key in chunk.key do
				local i, j, k = decode(chunk, key)
				local same = math.abs(occ[i][j][k] - chunk.newOcc[n]) <= TOLERANCE
					and math.abs(liq[i][j][k] - chunk.newLiq[n]) <= TOLERANCE
					and (chunk.newOcc[n] <= TOLERANCE or mat[i][j][k] == chunk.newMat[n])
				if same then
					mat[i][j][k], occ[i][j][k], liq[i][j][k] =
						chunk.oldMat[n], chunk.oldOcc[n], chunk.oldLiq[n]
					restored += 1
					any = true
				else
					kept += 1
				end
			end
			if any then
				services.Terrain:WriteVoxelChannels(
					regionOf(services, chunk),
					V,
					{ SolidMaterialIndex = mat, SolidOccupancy = occ, LiquidOccupancy = liq }
				)
			end
		end
		if services.yield then
			services.yield()
		end
	end
	return restored, kept
end

local NEIGH4 = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }

local function posText(cx: number, cz: number): string
	return string.format("x=%d, z=%d", cx * V + V / 2, cz * V + V / 2)
end

-- Reads every planned column plus a one-column ring (8 neighbours) before anything is written. Per column it keeps
-- the solid/liquid layers, the real ground top `rg` and the water surface `ws` (scanned upward to the true surface).
local function scan(services: any, plan: any): any
	local all: { [number]: any } = {}
	local entries: { any } = {}
	for _, c in plan.columns do
		all[cellKey(c.cx, c.cz)] = c
		table.insert(entries, c)
	end
	for _, c in plan.columns do
		for dx = -1, 1 do
			for dz = -1, 1 do
				local key = cellKey(c.cx + dx, c.cz + dz)
				if all[key] == nil then
					local r =
						{ cx = c.cx + dx, cz = c.cz + dz, bed = c.ground, ground = c.ground, ring = true }
					all[key] = r
					table.insert(entries, r)
				end
			end
		end
	end
	local world: any = { cur = {}, boxes = {} }
	for _, box in planBoxes(entries) do
		local cols: { any } = {}
		for i = 1, box.nx do
			for k = 1, box.nz do
				local e = all[cellKey(box.cx0 + i - 1, box.cz0 + k - 1)]
				if e ~= nil then
					table.insert(cols, { c = e, i = i, k = k })
				end
			end
		end
		local data
		for attempt = 1, 9 do
			data = services.Terrain:ReadVoxelChannels(
				services.makeRegion(
					box.cx0 * V,
					box.yLo,
					box.cz0 * V,
					(box.cx0 + box.nx) * V,
					box.yLo + box.ny * V,
					(box.cz0 + box.nz) * V
				),
				V,
				CHANNELS
			)
			-- terrain above a carved column would float, water above the window may continue: read higher
			local solidUp, liquidUp = false, false
			for _, e in cols do
				if data.LiquidOccupancy[e.i][box.ny][e.k] > LIQ_MIN then
					liquidUp = true
				end
				if
					not e.c.ring
					and data.SolidOccupancy[e.i][box.ny][e.k] > TOLERANCE
					and e.c.bed < box.yLo + (box.ny - 1) * V
				then
					solidUp = true
				end
			end
			if not solidUp and not liquidUp then
				break
			end
			if attempt == 9 then
				if solidUp then
					fail(
						"Das Gelände reicht über den bearbeiteten Bereich hinaus (zu hoch), Abbruch ohne Änderung."
					)
				end
				break
			end
			box.ny += 8
		end
		for _, e in cols do
			local o, l, rg, ws = {}, {}, nil, nil
			for j = 1, box.ny do
				o[j], l[j] = data.SolidOccupancy[e.i][j][e.k], data.LiquidOccupancy[e.i][j][e.k]
			end
			for j = box.ny, 1, -1 do
				local y = box.yLo + (j - 1) * V
				if rg == nil and o[j] > TOLERANCE then
					rg = y + o[j] * V
				end
				if ws == nil and l[j] > LIQ_MIN then
					ws = y + (o[j] + l[j]) * V
				end
			end
			world.cur[cellKey(e.c.cx, e.c.cz)] =
				{ cx = e.c.cx, cz = e.c.cz, y0 = box.yLo, occ = o, liq = l, rg = rg, ws = ws }
		end
		table.insert(world.boxes, box)
		if services.yield then
			services.yield()
		end
	end
	return world
end

-- Voxel value of a planned column. Layers below the fill floor yF are untouched.
local function newVoxel(c: any, yF: number, y: number, s0: number, l0: number, keepLiquid: boolean)
	if y < yF then
		return s0, l0, false
	end
	local b, top = c.bed, y + V
	if top <= b then
		return 1, 0, true
	end
	local s = quant(math.clamp((b - y) / V, 0, 1))
	local lq = 0
	if c.water ~= nil then
		local lo, hi = math.max(b, y), math.min(c.water, top)
		if hi > lo then
			lq = (hi - lo) / V
		end
	elseif keepLiquid and y < b then
		lq = l0
	end
	local l = quant(math.min(lq, 1 - s))
	if s >= 1 then
		l = 0 -- a full solid voxel holds no liquid
	end
	return s, l, false
end

-- Carved bed (bed <= real ground): solid only BED_LAYER below the bed. Raised bed: solid all the way down to the
-- real ground, at most MAX_FILL; an empty column cannot be filled.
local function floorFor(c: any, info: any, label: string): number
	local rg = info.rg
	if rg ~= nil and c.bed <= rg + 1e-6 then
		return math.floor((c.bed - BED_LAYER) / V) * V
	end
	if rg == nil or c.bed - rg > MAX_FILL then
		fail(
			string.format(
				"%s: Bei %s müsste mehr als %d Studs aufgeschüttet werden oder es fehlt Untergrund (Hohlraum). Abbruch ohne Änderung.",
				label,
				posText(c.cx, c.cz),
				MAX_FILL
			)
		)
	end
	return math.floor(rg / V) * V
end

local function occAt(st: any, y: number): number
	if st == nil then
		return 1
	end
	local j = (y - st.y0) // V + 1
	if j < 1 then
		return 1 -- below the scanned window: solid ground
	elseif j > #st.occ then
		return 0
	end
	return st.occ[j]
end

-- Studs of missing wall of the neighbour state `st` between the water column's bed and its level minus 0.5
-- (checked voxel by voxel, so caves and overhangs count). A neighbour holding water within `tol` is fine.
local function gap(level: number, bed: number, st: any, nLevel: number?, tol: number): number
	if nLevel ~= nil and math.abs(nLevel - level) <= tol then
		return 0
	end
	local lim, total = level - 0.5, 0
	local y = math.floor(bed / V) * V
	while y < lim do
		local o = occAt(st, y)
		local have = math.max(y, bed, if o > TOLERANCE then y + o * V else y)
		local need = math.min(y + V, lim)
		if have < need then
			total += need - have
		end
		y += V
	end
	return total
end

-- Containment on the merged result (planned columns + real current terrain and water). Fails before any write.
local function checkContainment(
	world: any,
	eff: { any },
	effBy: any,
	floors: any,
	keepLiquid: boolean,
	label: string
)
	local fin: any = {}
	for _, c in eff do
		local key = cellKey(c.cx, c.cz)
		local info = world.cur[key]
		local o, l = {}, {}
		for j = 1, #info.occ do
			o[j], l[j] = newVoxel(c, floors[key], info.y0 + (j - 1) * V, info.occ[j], info.liq[j], keepLiquid)
		end
		fin[key] = { y0 = info.y0, occ = o, liq = l }
	end
	local function levelOf(key: number): number?
		local c = effBy[key]
		if c ~= nil then
			return c.water
		end
		return world.cur[key].ws
	end
	for _, c in eff do
		if c.water ~= nil then
			for _, off in NEIGH4 do
				local nk = cellKey(c.cx + off[1], c.cz + off[2])
				local n = effBy[nk]
				local tol = if n ~= nil then 2 else 1
				if gap(c.water, c.bed, fin[nk] or world.cur[nk], levelOf(nk), tol) > GAP then
					fail(
						string.format(
							"%s: Das Wasser bei %s würde zum Nachbarn %s auslaufen (Wand fehlt oder Pegelsprung). Abbruch ohne Änderung.",
							label,
							posText(c.cx, c.cz),
							posText(c.cx + off[1], c.cz + off[2])
						)
					)
				end
			end
		end
	end
	for _, w in S.wetList(world) do
		for _, off in NEIGH4 do
			local nk = cellKey(w.cx + off[1], w.cz + off[2])
			local n = effBy[nk]
			if n ~= nil then
				local bed = w.rg or w.ws
				local before = gap(w.ws, bed, world.cur[nk], world.cur[nk].ws, 1)
				if gap(w.ws, bed, fin[nk], n.water, 1) > before + GAP then
					fail(
						string.format(
							"%s: Vorhandenes Wasser bei %s würde durch die Änderung bei %s auslaufen. Abbruch ohne Änderung.",
							label,
							posText(w.cx, w.cz),
							posText(n.cx, n.cz)
						)
					)
				end
			end
		end
	end
end

-- Existing water columns in the scanned area, sorted by key (deterministic).
function S.wetList(world: any): { any }
	local list = {}
	for key, info in world.cur do
		if info.ws ~= nil then
			info.key = key
			table.insert(list, info)
		end
	end
	table.sort(list, function(p, q)
		return p.key < q.key
	end)
	return list
end

local function writeBox(
	services: any,
	box: any,
	cols: { any },
	floors: any,
	bedIndex: number,
	keepLiquid: boolean,
	record: any
)
	local nx, ny, nz, yLo = box.nx, box.ny, box.nz, box.yLo
	local chunk: any = { minX = box.cx0 * V, minY = yLo, minZ = box.cz0 * V, nx = nx, ny = ny, nz = nz }
	local data = services.Terrain:ReadVoxelChannels(regionOf(services, chunk), V, CHANNELS)
	local mat, occ, liq = data.SolidMaterialIndex, data.SolidOccupancy, data.LiquidOccupancy
	chunk.key, chunk.oldMat, chunk.oldOcc, chunk.oldLiq = {}, {}, {}, {}
	chunk.newMat, chunk.newOcc, chunk.newLiq = {}, {}, {}
	table.insert(record.chunks, chunk) -- registered before writing, so a failed write is rolled back too
	for _, e in cols do
		local c, i, k = e.c, e.i, e.k
		local yF = floors[cellKey(c.cx, c.cz)]
		for j = 1, ny do
			local y = yLo + (j - 1) * V
			local m0, s0, l0 = mat[i][j][k], occ[i][j][k], liq[i][j][k]
			local s, l, filled = newVoxel(c, yF, y, s0, l0, keepLiquid)
			local m = m0
			if y >= yF then
				if filled then
					m = if c.bed - (y + V) < BED_LAYER or s0 <= TOLERANCE then bedIndex else m0
				else
					m = if s > 0 then bedIndex else 0
				end
			end
			if math.abs(s - s0) > 1e-6 or math.abs(l - l0) > 1e-6 or (s > 0 and m ~= m0) then
				local n = #chunk.key + 1
				chunk.key[n] = ((i - 1) * ny + (j - 1)) * nz + k
				chunk.oldMat[n], chunk.oldOcc[n], chunk.oldLiq[n] = m0, s0, l0
				chunk.newMat[n], chunk.newOcc[n], chunk.newLiq[n] = m, s, l
				mat[i][j][k], occ[i][j][k], liq[i][j][k] = m, s, l
			end
		end
	end
	if #chunk.key > 0 then
		services.Terrain:WriteVoxelChannels(
			regionOf(services, chunk),
			V,
			{ SolidMaterialIndex = mat, SolidOccupancy = occ, LiquidOccupancy = liq }
		)
		record.changed += #chunk.key
	end
end

-- `rebuild(contacts)` (river only) returns a new plan whose levels follow existing water that touches the channel.
function S.apply(plan: any, services: any, label: string, rebuild: ((any) -> any)?): any
	if type(plan) ~= "table" or type(plan.columns) ~= "table" then
		fail(label .. ": ungültiger Plan.")
	end
	local bedIndex = S.MATERIALS[plan.material]
	if bedIndex == nil then
		fail(label .. ": unbekanntes Material.")
	end
	local keepLiquid = plan.liquid == "keep"
	local world = scan(services, plan)
	local rebuilt = false
	local wet = S.wetList(world)
	if #wet > 0 then
		if rebuild == nil then
			fail(
				string.format(
					"%s: Vorhandenes Wasser bei %s berührt den Bereich. Wähle einen Ort ohne Wasser. Abbruch ohne Änderung.",
					label,
					posText(wet[1].cx, wet[1].cz)
				)
			)
		end
		local byKey = {}
		for _, c in plan.columns do
			byKey[cellKey(c.cx, c.cz)] = c
		end
		local contacts = {}
		for _, w in wet do
			local touches = false
			for dx = -1, 1 do
				for dz = -1, 1 do
					local c = byKey[cellKey(w.cx + dx, w.cz + dz)]
					touches = touches or (c ~= nil and c.water ~= nil)
				end
			end
			if touches then
				table.insert(contacts, { cx = w.cx, cz = w.cz, level = w.ws })
			end
		end
		if #contacts > 0 then
			plan = rebuild(contacts)
			world = scan(services, plan)
			rebuilt = true
		end
	end
	-- existing water columns are never modified
	local eff, effBy, floors = {}, {}, {}
	for _, c in plan.columns do
		local key = cellKey(c.cx, c.cz)
		local info = world.cur[key]
		if info.ws == nil then
			table.insert(eff, c)
			effBy[key] = c
			floors[key] = floorFor(c, info, label)
		end
	end
	checkContainment(world, eff, effBy, floors, keepLiquid, label)

	local record: any = { kind = plan.kind, chunks = {}, changed = 0, columns = #eff }
	local ok, err = pcall(function()
		for _, box in world.boxes do
			local cols: { any } = {}
			for i = 1, box.nx do
				for k = 1, box.nz do
					local c = effBy[cellKey(box.cx0 + i - 1, box.cz0 + k - 1)]
					if c ~= nil then
						table.insert(cols, { c = c, i = i, k = k })
					end
				end
			end
			if #cols > 0 then
				writeBox(services, box, cols, floors, bedIndex, keepLiquid, record)
				if services.yield then
					services.yield()
				end
			end
		end
	end)
	if not ok then
		pcall(S.restore, services, record)
		error(err, 0)
	end
	record.summary =
		string.format("%s: %d Spalten, %d Voxel geändert", label, record.columns, record.changed)
	if rebuilt then
		record.summary ..= "; Pegel an vorhandenes Wasser angepasst"
	end
	return record
end

function S.remove(record: any, services: any, label: string): any
	if type(record) ~= "table" or type(record.chunks) ~= "table" then
		fail(label .. ": ungültiger Eintrag zum Entfernen.")
	end
	local restored, kept = S.restore(services, record)
	return {
		summary = string.format("%d Voxel zurückgesetzt, %d behalten (danach verändert)", restored, kept),
	}
end

------------------------------------------------------------------------------------------------------------------------
-- The river module
------------------------------------------------------------------------------------------------------------------------

local M: any = {}
M.shared = S
M.id = "river"
M.title = "Fluss"
M.inputs = "path"
M.params = {
	S.num("seed", "Seed", 7, 0, 99999),
	S.num("width", "Breite (Studs)", 20, 6, 80),
	S.num("depth", "Tiefe unter Wasser (Studs)", 4, 1, 20),
	S.num("bankDepth", "Wasserspiegel unter Gelände (Studs)", 2, 0, 12),
	S.num("bankSlope", "Uferneigung (Höhe pro Stud)", 0.7, 0.2, 3),
	S.num("leveeWidth", "Deichbreite (Studs)", 8, 0, 24),
	S.num("maxCut", "Maximaler Schnitt (Studs)", 30, 4, 80),
	S.num("wobble", "Windung (Studs)", 8, 0, 40),
	S.materialParam("bedMaterial", "Flussbett-Material", "Sand"),
	{
		key = "flow",
		label = "Fließrichtung",
		type = "choice",
		default = "auto",
		options = { "auto", "klickreihenfolge" },
	},
}

local function unreconcilable(why: string)
	fail(
		"Fluss: Das vorhandene Wasser am Fluss lässt sich nicht in ein Gefälle einpassen ("
			.. why
			.. "). Abbruch ohne Änderung."
	)
end

-- Adjusts the water levels (flow order) to existing water: `held[n]` = surface of the water touching centre point n.
-- Raised to max(level, L) at and around contacts (also upstream, so the level never rises), then clamped to
-- min(level, L) from the first contact downstream; a few points either side share the contact level.
local LEVEL_NOISE = 0.05

local function reconcile(lev: { number }, held: { [number]: number })
	local N = #lev
	local list = {}
	for n in held do
		table.insert(list, n)
	end
	table.sort(list)
	local win: { [number]: number } = {}
	for _, n in list do
		win[n] = held[n]
	end
	for off = 1, 3 do
		for _, n in list do
			for _, m in { n - off, n + off } do
				if m >= 1 and m <= N and win[m] == nil then
					win[m] = held[n]
				end
			end
		end
	end
	for m = 1, N do
		if win[m] ~= nil then
			lev[m] = math.max(lev[m], win[m])
		end
	end
	for m = N - 1, 1, -1 do
		lev[m] = math.max(lev[m], lev[m + 1])
	end
	local cur: number? = nil
	local last = 0
	for m = 1, N do
		if win[m] ~= nil then
			cur, last = win[m], m
		end
		if cur ~= nil then
			lev[m] = math.min(lev[m], cur)
		end
	end
	-- no waterfalls next to the contact: at most 1.2 studs per 4-stud point, falling in from upstream and away downstream
	for m = N - 1, 1, -1 do
		lev[m] = math.min(lev[m], lev[m + 1] + 1.2)
	end
	for m = last + 1, N do
		lev[m] = math.max(lev[m], lev[m - 1] - 1.2)
	end
	-- one level lake reads a little differently from column to column (occupancy is stored in 1/255 steps), so a
	-- rise within LEVEL_NOISE is flattened, not refused
	for m = 2, N do
		if lev[m] > lev[m - 1] + LEVEL_NOISE then
			unreconcilable(string.format("Pegel steigt bei Punkt %d", m))
		end
		lev[m] = math.min(lev[m], lev[m - 1])
	end
	for _, n in list do
		if math.abs(lev[n] - held[n]) > 1 then
			unreconcilable(string.format("Pegel %.1f statt %.1f bei Punkt %d", lev[n], held[n], n))
		end
	end
end

-- `contacts` = existing water touching the channel ({cx, cz, level}); only apply passes them (rebuild).
function S.riverPlan(p: any, path: { any }, sampleHeight: (number, number) -> number, contacts: { any }?): any
	local pts = S.centreLine(path, p.seed, p.wobble)
	local ground = {}
	for i, pt in pts do
		local g = sampleHeight(pt.x, pt.z)
		if not finite(g) then
			fail("Die Geländehöhe an einer Stelle ist ungültig.")
		end
		ground[i] = g
	end
	-- the real water surface counts at contact points (sampleHeight may return the lakebed under it)
	local heldAt: { [number]: number } = {}
	for _, ct in contacts or {} do
		local px, pz = ct.cx * V + V / 2, ct.cz * V + V / 2
		local bi, bd = 1, math.huge
		for i, pt in pts do
			local d2 = (pt.x - px) ^ 2 + (pt.z - pz) ^ 2
			if d2 < bd then
				bi, bd = i, d2
			end
		end
		local old = heldAt[bi]
		if old ~= nil and math.abs(old - ct.level) > 1 then
			unreconcilable(string.format("%.1f gegen %.1f", old, ct.level))
		end
		heldAt[bi] = math.max(old or -math.huge, ct.level)
		ground[bi] = math.max(ground[bi], ct.level + p.bankDepth)
	end
	local reversed = p.flow == "auto" and ground[#ground] > ground[1]
	local centre = {}
	local level = math.huge
	local lev, held = {}, {}
	for n = 1, #pts do
		local i = if reversed then #pts + 1 - n else n
		level = math.min(level, ground[i] - p.bankDepth) -- the water never rises along the flow
		lev[n] = level
		held[n] = heldAt[i]
	end
	if next(heldAt) ~= nil then
		reconcile(lev, held)
	end
	for n = 1, #pts do
		local i = if reversed then #pts + 1 - n else n
		centre[n] = { x = pts[i].x, z = pts[i].z, ground = ground[i], water = lev[n] }
	end
	-- banks use the level of a few points upstream (12 studs), so water that is a little higher upstream
	-- never meets a bank column that sits lower because the level has already dropped there
	for n = 1, #centre do
		centre[n].bankWater = centre[math.max(1, n - 3)].water
	end
	local half = p.width / 2
	local reach = math.min(240, half + p.leveeWidth + math.max(p.maxCut, 16) / p.bankSlope + 4)
	local columns = {}
	for _, e in S.nearest(centre, reach, MAX_COLUMNS * 3) do
		local a, b = centre[e.i], centre[e.i + 1]
		local water = a.water + (b.water - a.water) * e.t
		local bankWater = a.bankWater + (b.bankWater - a.bankWater) * e.t
		local g = S.groundAt(sampleHeight, e.cx, e.cz)
		local d = math.sqrt(e.d2)
		local bed, wet
		if d <= half then
			local u = d / half
			bed, wet = water - p.depth * (1 - u * u), water
		else
			bed = S.outsideBed(d - half, bankWater, p.bankSlope, p.leveeWidth, g)
		end
		if g - bed > p.maxCut then
			fail(
				string.format(
					"Der Fluss müsste %.1f Studs tief ins Gelände schneiden (erlaubt: %.1f). Wähle eine flachere Strecke, weniger Tiefe oder erhöhe den maximalen Schnitt.",
					g - bed,
					p.maxCut
				)
			)
		end
		bed = S.taper(bed, g, (reach - d) * math.max(p.bankSlope, 1), wet ~= nil)
		S.keep(columns, e.cx, e.cz, bed, wet, g)
	end
	if #columns > MAX_COLUMNS then
		S.tooMany(#columns)
	end
	local plan = S.stats(columns)
	plan.kind, plan.seed, plan.material, plan.liquid = "river", p.seed, p.bedMaterial, "set"
	plan.reversed, plan.columns, plan.centre = reversed, columns, centre
	plan.params, plan.path = p, path -- apply rebuilds the plan from these when existing water touches the channel
	return plan
end

function M.plan(params: any, input: any, sampleHeight: (number, number) -> number): any
	local p = S.resolve(M.params, params)
	return S.riverPlan(p, S.readPath(input, "Der Fluss"), sampleHeight, nil)
end

function M.apply(plan: any, services: any): any
	return S.apply(plan, services, "Fluss", function(contacts)
		-- the shell passes newSampler() (a fresh voxel sampler per run); sampleHeight is the plain form
		local sample = if services.newSampler then services.newSampler() else services.sampleHeight
		if type(plan.params) ~= "table" or type(sample) ~= "function" then
			fail(
				"Fluss: Vorhandenes Wasser berührt den Fluss, der Pegel lässt sich nicht anpassen. Abbruch ohne Änderung."
			)
		end
		return S.riverPlan(plan.params, plan.path, sample, contacts)
	end)
end

function M.remove(record: any, services: any): any
	return S.remove(record, services, "Fluss")
end

return M
