--!strict
-- Collected map input for one module: a point, a path or an area (polygon). Pure Luau.

local InputState = {}
InputState.__index = InputState

export type Point = { x: number, y: number, z: number }
export type State = typeof(setmetatable({} :: { kind: string, points: { Point } }, InputState))

local NEEDED = { point = 1, path = 2, area = 3, none = 0 }

function InputState.new(kind: string): State
	assert(NEEDED[kind] ~= nil, "unknown input kind " .. tostring(kind))
	return setmetatable({ kind = kind, points = {} }, InputState)
end

local function valid(p: any): boolean
	return type(p) == "table"
		and type(p.x) == "number"
		and type(p.y) == "number"
		and type(p.z) == "number"
		and p.x == p.x
		and p.y == p.y
		and p.z == p.z
		and math.abs(p.x) < 1e7
		and math.abs(p.y) < 1e7
		and math.abs(p.z) < 1e7
end

-- Adds a picked point: a point input keeps only the latest, path/area append, none ignores. Returns false if invalid.
function InputState.add(self: State, p: Point): boolean
	if self.kind == "none" or not valid(p) then
		return false
	end
	local copy = { x = p.x, y = p.y, z = p.z }
	if self.kind == "point" then
		self.points = { copy }
	else
		table.insert(self.points, copy)
	end
	return true
end

function InputState.undo(self: State): boolean
	if #self.points == 0 then
		return false
	end
	table.remove(self.points)
	return true
end

function InputState.clear(self: State)
	self.points = {}
end

function InputState.count(self: State): number
	return #self.points
end

function InputState.needed(self: State): number
	return NEEDED[self.kind]
end

function InputState.isReady(self: State): boolean
	return #self.points >= NEEDED[self.kind]
end

-- Value handed to plan(): {point=} | {path=} | {area=} | {}. Copies, so a later pick cannot change a stored plan.
function InputState.value(self: State): any
	local list = {}
	for _, p in self.points do
		table.insert(list, { x = p.x, y = p.y, z = p.z })
	end
	if self.kind == "point" then
		return { point = list[1] }
	elseif self.kind == "path" then
		return { path = list }
	elseif self.kind == "area" then
		return { area = list }
	end
	return {}
end

-- Polygon area in square studs (shoelace, x/z plane).
function InputState.polygonArea(points: { Point }): number
	local sum = 0
	for i = 1, #points do
		local a, b = points[i], points[i % #points + 1]
		sum += a.x * b.z - b.x * a.z
	end
	return math.abs(sum) / 2
end

function InputState.pathLength(points: { Point }): number
	local len = 0
	for i = 2, #points do
		len += math.sqrt((points[i].x - points[i - 1].x) ^ 2 + (points[i].z - points[i - 1].z) ^ 2)
	end
	return len
end

-- Short text for the window.
function InputState.describe(self: State): string
	local n = #self.points
	if self.kind == "none" then
		return "Keine Eingabe nötig"
	elseif self.kind == "point" then
		if n == 0 then
			return "Noch kein Punkt gewählt"
		end
		local p = self.points[1]
		return ("Punkt: x %d, z %d"):format(math.floor(p.x + 0.5), math.floor(p.z + 0.5))
	elseif self.kind == "path" then
		return ("Pfad: %d Punkte, %d Studs lang (mind. 2)"):format(
			n,
			math.floor(InputState.pathLength(self.points))
		)
	end
	return ("Fläche: %d Ecken, %d Studs² (mind. 3)"):format(
		n,
		math.floor(InputState.polygonArea(self.points))
	)
end

return InputState
