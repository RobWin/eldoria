--!strict
-- Tests for slice G4a: grid inventory layout maths and view model in UiLayout, plus source guards for
-- EldoriaInventoryGrid.luau and its EldoriaClient hook. Subject: { layout, protocol, read = fs.readFile }.
type Case = { name: string, run: (any) -> () }

local function has(text: string, needle: string): boolean
	return string.find(text, needle, 1, true) ~= nil
end

local function stack(
	id: string,
	itemId: string,
	x: number,
	y: number,
	w: number,
	h: number,
	rotated: boolean?,
	qty: number?
)
	return {
		instanceId = id,
		itemId = itemId,
		quantity = qty or 1,
		secured = false,
		x = x,
		y = y,
		rotated = rotated == true,
		w = w,
		h = h,
	}
end

local function snap(rev: number, stacks: { any }, w: number?, h: number?)
	return { t = "snapshot", rev = rev, w = w or 10, h = h or 6, stacks = stacks }
end

local function model(layout: any, stacks: { any }, rev: number?): any
	local m = layout.invNewModel()
	assert(layout.invApplySnapshot(m, snap(rev or 7, stacks)), "snapshot applies")
	return m
end

-- Every command the planner builds must be accepted by the real protocol validator.
local function validCommand(protocol: any, cmd: any, op: string)
	assert(cmd ~= nil and cmd.op == op, "command " .. op .. " expected")
	local clean, err = protocol.validateCommand(cmd)
	assert(clean ~= nil, "validateCommand rejected " .. op .. ": " .. tostring(err))
	for k, v in pairs(cmd) do
		assert(clean[k] == v, "validator changed field " .. k)
	end
end

local function check(cond: any, msg: string?)
	assert(cond, msg or "check failed")
end

local CLIENT = "src/client/EldoriaInventoryGrid.luau"

local cases: { Case } = {
	{
		name = "g4 cellFromPoint: inside, bounds, gaps and bad input",
		run = function(s)
			local L = s.layout
			local cx, cy = L.cellFromPoint(10, 20, 40, 4, 10, 20, 10, 6)
			assert(cx == 0 and cy == 0, "top-left pixel is cell 0,0")
			cx, cy = L.cellFromPoint(10, 20, 40, 4, 10 + 44 * 3 + 39, 20 + 44 * 5 + 39, 10, 6)
			assert(cx == 3 and cy == 5, "last pixel of cell 3,5")
			cx = L.cellFromPoint(10, 20, 40, 4, 10 + 40, 25, 10, 6)
			assert(cx == nil, "gap between cell 0 and 1")
			cx = L.cellFromPoint(10, 20, 40, 4, 9, 25, 10, 6)
			assert(cx == nil, "left of the grid")
			cx = L.cellFromPoint(10, 20, 40, 4, 10 + 44 * 10, 25, 10, 6)
			assert(cx == nil, "right of the last column")
			cx = L.cellFromPoint(10, 20, 40, 4, 12, 20 + 44 * 6, 10, 6)
			assert(cx == nil, "below the last row")
			cx = L.cellFromPoint(0, 0, 40, 0, 79.9, 0, 10, 6)
			assert(cx == 1, "no gap: cells touch")
			assert(L.cellFromPoint(0, 0, 40, 4, 0 / 0, 1, 10, 6) == nil, "NaN point")
			assert(L.cellFromPoint(0, 0, 0, 4, 1, 1, 10, 6) == nil, "zero cell size")
			assert(L.cellFromPoint(0, 0, 40, -1, 1, 1, 10, 6) == nil, "negative gap")
			assert(L.cellFromPoint(0, 0, 40, 4, 1, 1, 0, 6) == nil, "zero columns")
			assert(L.cellFromPoint(0, 0, 40, 4, math.huge, 1, 10, 6) == nil, "infinite point")
		end,
	},
	{
		name = "g4 stackCellFromGapPoint: gaps inside a stack hit it, other gaps do not",
		run = function(s)
			local L = s.layout
			-- cell 40, gap 4: pitch 44
			local stacks = {
				stack("a", "wood", 1, 1, 2, 1), -- x 44..128, y 44..84
				stack("b", "stone", 5, 0, 2, 2), -- x 220..304, y 0..84
				stack("c", "ore", 0, 3, 2, 1), -- x 0..84, y 132..172
				stack("d", "ore", 0, 4, 2, 1), -- x 0..84, y 176..216
			}
			local cx, cy = L.stackCellFromGapPoint(stacks, 40, 4, 86, 60)
			check(cx == 1 and cy == 1, "vertical gap inside the 2x1")
			cx, cy = L.stackCellFromGapPoint(stacks, 40, 4, 240, 42)
			check(cx == 5 and cy == 0, "horizontal gap inside the 2x2")
			cx, cy = L.stackCellFromGapPoint(stacks, 40, 4, 262, 42)
			check(cx == 5 and cy == 0, "4-cell cross point of the 2x2")
			cx = L.stackCellFromGapPoint(stacks, 40, 4, 130, 60)
			check(cx == nil, "gap between a stack and an empty cell")
			cx = L.stackCellFromGapPoint(stacks, 40, 4, 86, 130)
			check(cx == nil, "gap above a stack")
			cx = L.stackCellFromGapPoint(
				{ stack("a", "wood", 0, 0, 1, 1), stack("b", "x", 1, 0, 1, 1) },
				40,
				4,
				42,
				10
			)
			check(cx == nil, "gap between two different stacks")
			cx = L.stackCellFromGapPoint(stacks, 40, 4, 42, 174)
			check(cx == nil, "cross point between two vertically stacked 2x1s")
			cx = L.stackCellFromGapPoint(stacks, 40, 4, 0 / 0, 60)
			check(cx == nil, "NaN point")
			cx = L.stackCellFromGapPoint(stacks, 40, 4, math.huge, 60)
			check(cx == nil, "infinite point")
			local bad: { any } = { 1, "x", false, { x = "a" } }
			cx = L.stackCellFromGapPoint(bad, 40, 4, 86, 60)
			check(cx == nil, "non-table and malformed stacks do not throw")
			cx = L.stackCellFromGapPoint(nil, 40, 4, 86, 60)
			check(cx == nil, "non-table stacks list")
			cx = L.stackCellFromGapPoint(stacks, 0, 4, 86, 60)
			check(cx == nil, "zero cell size")
		end,
	},
	{
		name = "g4 gap point inside the selected stack plans deselect",
		run = function(s)
			local L = s.layout
			local m = model(L, { stack("a", "wood", 1, 1, 2, 1) })
			check(L.invClick(m, 1, 1).kind == "select")
			local cx, cy = L.stackCellFromGapPoint(m.stacks, 40, 4, 86, 60)
			check(cx ~= nil and L.invPlan(m, cx, cy).kind == "deselect")
		end,
	},
	{
		name = "g4 footprintRect: pixel rectangle with gaps",
		run = function(s)
			local r = s.layout.footprintRect(2, 1, 1, 1, 40, 4)
			assert(r.x == 88 and r.y == 44 and r.w == 40 and r.h == 40, "1x1")
			r = s.layout.footprintRect(0, 0, 2, 3, 40, 4)
			assert(r.x == 0 and r.y == 0 and r.w == 84 and r.h == 128, "2x3 spans the inner gaps")
			r = s.layout.footprintRect(3, 2, 2, 2, 30, 0)
			assert(r.x == 90 and r.y == 60 and r.w == 60 and r.h == 60, "no gap")
		end,
	},
	{
		name = "g4 rotateFootprint swaps once and is an involution",
		run = function(s)
			local a, b = s.layout.rotateFootprint(2, 3)
			check(a == 3 and b == 2)
			local c, d = s.layout.rotateFootprint(a, b)
			check(c == 2 and d == 3)
		end,
	},
	{
		name = "g4 fitsPreview: bounds, overlap, ignoreId, edges and bad input",
		run = function(s)
			local L = s.layout
			local st = { stack("a", "wood", 2, 1, 2, 2), stack("b", "stone", 0, 0, 1, 1) }
			assert(L.fitsPreview(st, 10, 6, 4, 1, 2, 2) == true, "free area next to a")
			assert(L.fitsPreview(st, 10, 6, 3, 2, 1, 1) == false, "overlaps a")
			assert(L.fitsPreview(st, 10, 6, 1, 0, 1, 1) == true, "touching edges is not overlap")
			assert(L.fitsPreview(st, 10, 6, 2, 1, 2, 2, "a") == true, "a does not block itself")
			assert(L.fitsPreview(st, 10, 6, 2, 1, 2, 2, "b") == false, "ignoring b does not free a")
			assert(L.fitsPreview(st, 10, 6, 8, 4, 2, 2) == true, "exactly the bottom-right corner")
			assert(L.fitsPreview(st, 10, 6, 9, 4, 2, 2) == false, "one column too far")
			assert(L.fitsPreview(st, 10, 6, 8, 5, 2, 2) == false, "one row too far")
			assert(L.fitsPreview(st, 10, 6, -1, 0, 1, 1) == false, "negative x")
			assert(L.fitsPreview(st, 10, 6, 0, -1, 1, 1) == false, "negative y")
			assert(L.fitsPreview({}, 10, 6, 0, 0, 10, 6) == true, "full grid footprint in an empty grid")
			assert(L.fitsPreview({}, 10, 6, 0, 0, 11, 1) == false, "wider than the grid")
			assert(L.fitsPreview({}, 10, 6, 0.5, 0, 1, 1) == false, "fractional x")
			assert(L.fitsPreview({}, 10, 6, 0 / 0, 0, 1, 1) == false, "NaN x")
			assert(L.fitsPreview({}, 10, 6, 0, 0, 0, 1) == false, "zero width")
			assert(L.fitsPreview({}, 0, 6, 0, 0, 1, 1) == false, "zero columns")
			assert(L.fitsPreview(nil, 10, 6, 0, 0, 1, 1) == false, "no stacks table")
		end,
	},
	{
		name = "g4 cellSizeFor: limits by the tighter axis, clamps, bad input",
		run = function(s)
			local L = s.layout
			assert(L.cellSizeFor(1000, 1000, 10, 6, 3, 32, 52) == 52, "max clamp")
			assert(
				L.cellSizeFor(300, 1000, 10, 6, 3, 32, 52) == 27
					or L.cellSizeFor(300, 1000, 10, 6, 3, 32, 52) == 32,
				"min clamp"
			)
			assert(L.cellSizeFor(523, 1000, 10, 6, 3, 32, 60) == 49, "by width: (523-27)/10 = 49.6")
			assert(L.cellSizeFor(1000, 200, 10, 6, 3, 20, 60) == 30, "by height: (200-15)/6 = 30.8")
			assert(L.cellSizeFor(0 / 0, 100, 10, 6, 3, 32, 52) == 32, "NaN falls back to the minimum")
			assert(L.cellSizeFor(500, 500, 0, 6, 3, 32, 52) == 32, "zero columns")
			assert(L.cellSizeFor(500, 500, 10, 6, -5, 32, 52) == 50, "negative gap treated as 0")
		end,
	},
	{
		name = "g4 grid fits 1280x720: default panel is smaller than the view",
		run = function(s)
			local L = s.layout
			local size = L.cellSizeFor(math.min(540, 1280 - 40), math.max(0, 720 - 260), 10, 6, 3, 32, 52)
			local w = 10 * size + 9 * 3
			local h = 6 * size + 5 * 3
			assert(w + 20 + 16 <= 1280 and 28 + h + 20 + 54 + 10 <= 720, "panel fits")
		end,
	},
	{
		name = "g4 throttle: burst, refill, non-finite time",
		run = function(s)
			local L = s.layout
			local t = L.throttleNew(4)
			for _ = 1, 4 do
				assert(L.throttleTake(t, 100, 8, 4) == true, "burst allows 4")
			end
			assert(L.throttleTake(t, 100, 8, 4) == false, "fifth at the same instant is refused")
			assert(L.throttleTake(t, 100.125, 8, 4) == true, "0.125 s refills one token at 8/s")
			assert(L.throttleTake(t, 100.125, 8, 4) == false, "and only one")
			assert(L.throttleTake(t, 200, 8, 4) == true, "long wait refills")
			assert(t.tokens <= 4, "never above the burst")
			assert(L.throttleTake(t, 0 / 0, 8, 4) == false, "NaN time refused")
			assert(L.throttleTake(t, 150, 8, 4) == true, "time going backwards does not crash or gain tokens")
		end,
	},
	{
		name = "g4 rejectText: toast texts, stale is silent",
		run = function(s)
			local L = s.layout
			for _, code in ipairs({
				"full",
				"no_room",
				"not_allowed",
				"rate_limited",
				"out_of_range",
				"unavailable",
			}) do
				local text = L.rejectText(code)
				assert(type(text) == "string" and #text > 0 and #text <= 30, code .. " has a short text")
			end
			assert(L.rejectText("stale") == nil, "stale waits for the snapshot")
			check(L.rejectText("nonsense") == nil and L.rejectText(5) == nil and L.rejectText(nil) == nil)
		end,
	},
	{
		name = "g4 apply snapshot: replaces state, keeps selection only while the stack exists",
		run = function(s)
			local L = s.layout
			local m: any = L.invNewModel()
			check(m.hasSnapshot == false and m.cols == 10 and m.rows == 6)
			check(L.invApplySnapshot(m, nil) == false and L.invApplySnapshot(m, { t = "loot" }) == false)
			assert(
				L.invApplySnapshot(
					m,
					snap(5, { stack("a", "wood", 0, 0, 1, 1), stack("b", "stone", 3, 0, 2, 1) }, 8, 5)
				)
			)
			check(m.hasSnapshot and m.rev == 5 and m.cols == 8 and m.rows == 5 and #m.stacks == 2)
			L.invClick(m, 3, 0)
			check(m.selectedId == "b")
			check(L.invToggleRotate(m) and m.pendingRot == true)
			check(L.invApplySnapshot(m, snap(6, { stack("b", "stone", 3, 0, 1, 2, true) })))
			assert(m.selectedId == "b" and m.pendingRot == false, "selection kept, rotate preview cleared")
			check(L.invApplySnapshot(m, snap(7, { stack("a", "wood", 0, 0, 1, 1) })))
			assert(m.selectedId == nil, "selection dropped when the stack is gone")
			assert(L.invApplySnapshot(m, snap(3, {})) == false and m.rev == 7, "older revision ignored")
			assert(L.invApplySnapshot(m, snap(7, {})) == true, "same revision applies")
		end,
	},
	{
		name = "g4 click flow: select, deselect, none",
		run = function(s)
			local L = s.layout
			local m = model(L, { stack("a", "wood", 1, 1, 2, 1), stack("b", "stone", 5, 5, 1, 1) })
			assert(L.invClick(m, 0, 0).kind == "none" and m.selectedId == nil, "empty cell without selection")
			assert(
				L.invClick(m, 2, 1).kind == "select" and m.selectedId == "a",
				"any cell of the footprint selects"
			)
			assert(L.invClick(m, 1, 1).kind == "deselect" and m.selectedId == nil, "click own stack again")
			assert(L.invClick(m, 0 / 0, 1).kind == "none", "NaN cell")
			local empty = L.invNewModel()
			assert(L.invClick(empty, 1, 1).kind == "none", "no snapshot yet: nothing to plan")
			check(L.invBuildDrop(empty) == nil)
		end,
	},
	{
		name = "g4 move command: free target, blocked target, rotated flag, rev",
		run = function(s)
			local L, P = s.layout, s.protocol
			local m = model(L, {
				stack("a", "wood", 0, 0, 1, 2),
				stack("b", "stone", 4, 0, 2, 2),
				stack("z", "plank", 2, 4, 1, 1),
			}, 41)
			L.invClick(m, 0, 1)
			local plan = L.invClick(m, 7, 3)
			check(plan.kind == "move" and plan.rect.x == 7 and plan.rect.w == 1 and plan.rect.h == 2)
			validCommand(P, plan.cmd, "move")
			check(
				plan.cmd.id == "a"
					and plan.cmd.x == 7
					and plan.cmd.y == 3
					and plan.cmd.rot == 0
					and plan.cmd.rev == 41
			)
			assert(m.selectedId == "a", "selection stays until the server answers")
			local occupied = L.invPlan(m, 5, 1)
			assert(
				occupied.kind == "select" and occupied.cmd == nil,
				"occupied target of another item never plans a move"
			)
			local edge = L.invPlan(m, 9, 5)
			assert(edge.kind == "blocked" and edge.cmd == nil, "1x2 at the bottom row runs out of the grid")
			local overlap = L.invPlan(m, 2, 3)
			assert(
				overlap.kind == "blocked" and overlap.cmd == nil,
				"free anchor cell but the 1x2 footprint overlaps z"
			)
		end,
	},
	{
		name = "g4 rotate: preview swaps once, move carries the absolute rot, in-place uses the rotate op",
		run = function(s)
			local L, P = s.layout, s.protocol
			-- an unrotated 2x1 and a rotated 1x2 (the snapshot w,h are already effective)
			local m =
				model(L, { stack("a", "plank", 0, 0, 2, 1, false), stack("r", "rail", 5, 0, 1, 2, true) }, 3)
			L.invClick(m, 0, 0)
			check(L.invToggleRotate(m) and m.pendingRot)
			local w, h = L.invPreviewSize(m)
			assert(w == 1 and h == 2, "preview swaps once")
			local plan = L.invClick(m, 8, 2)
			check(plan.kind == "move" and plan.rect.w == 1 and plan.rect.h == 2)
			validCommand(P, plan.cmd, "move")
			assert(plan.cmd.rot == 1, "unrotated stack previewed rotated asks for rot=1")
			-- toggling twice returns to the original footprint
			check(L.invToggleRotate(m) and m.pendingRot == false)
			w, h = L.invPreviewSize(m)
			check(w == 2 and h == 1)
			-- a rotated stack previewed rotated goes back to rot=0 with its w,h NOT swapped again
			L.invClick(m, 5, 1) -- selects r (own cell of another stack, merge not possible: different item)
			check(m.selectedId == "r")
			w, h = L.invPreviewSize(m)
			assert(w == 1 and h == 2, "drawn footprint taken as is")
			check(L.invToggleRotate(m))
			w, h = L.invPreviewSize(m)
			check(w == 2 and h == 1)
			local back = L.invClick(m, 3, 3)
			check(back.kind == "move" and back.cmd.rot == 0 and back.rect.w == 2 and back.rect.h == 1)
			validCommand(P, back.cmd, "move")
			-- in place: click the selected stack with the preview on
			local inPlace = L.invClick(m, 5, 0)
			check(inPlace.kind == "rotate" or inPlace.kind == "blocked")
			local m2 = model(L, { stack("a", "plank", 0, 0, 2, 1) }, 9)
			L.invClick(m2, 0, 0)
			L.invToggleRotate(m2)
			local rp = L.invClick(m2, 1, 0)
			check(rp.kind == "rotate" and rp.cmd.op == "rotate" and rp.cmd.rev == 9)
			validCommand(P, rp.cmd, "rotate")
			check(rp.rect.w == 1 and rp.rect.h == 2)
			-- in place but blocked by a neighbour
			local m3 = model(L, { stack("a", "plank", 0, 0, 2, 1), stack("n", "stone", 0, 1, 1, 1) })
			L.invClick(m3, 0, 0)
			L.invToggleRotate(m3)
			local bp = L.invClick(m3, 0, 0)
			check(bp.kind == "blocked" and bp.cmd == nil)
			-- square stacks cannot rotate; nothing selected cannot rotate
			local m4 = model(L, { stack("q", "stone", 0, 0, 2, 2) })
			check(L.invToggleRotate(m4) == false)
			L.invClick(m4, 0, 0)
			check(L.invToggleRotate(m4) == false and m4.pendingRot == false)
		end,
	},
	{
		name = "g4 merge: same item merges into the target stack, other item selects it",
		run = function(s)
			local L, P = s.layout, s.protocol
			local m = model(L, {
				stack("a", "wood", 0, 0, 1, 1, false, 10),
				stack("b", "wood", 4, 2, 2, 1, false, 20),
				stack("c", "stone", 8, 5, 1, 1),
			}, 12)
			L.invClick(m, 0, 0)
			local plan = L.invClick(m, 5, 2) -- second cell of b
			assert(plan.kind == "merge", "same item")
			validCommand(P, plan.cmd, "merge")
			assert(
				plan.cmd.id == "a" and plan.cmd.x == 4 and plan.cmd.y == 2 and plan.cmd.rev == 12,
				"merge targets the stack top-left"
			)
			check(m.selectedId == "a")
			local other = L.invClick(m, 8, 5)
			assert(
				other.kind == "select" and other.cmd == nil and m.selectedId == "c",
				"different item just selects"
			)
			local sec = model(L, { stack("a", "wood", 0, 0, 1, 1), stack("b", "wood", 1, 0, 1, 1) })
			sec.stacks[2].secured = true
			L.invClick(sec, 0, 0)
			assert(L.invPlan(sec, 1, 0).kind == "select", "secured mismatch never plans a merge")
		end,
	},
	{
		name = "g4 drop: whole stack, protocol-valid, none without selection",
		run = function(s)
			local L, P = s.layout, s.protocol
			local m = model(L, { stack("a", "wood", 0, 0, 1, 1, false, 30) }, 99)
			assert(L.invBuildDrop(m) == nil, "nothing selected")
			L.invClick(m, 0, 0)
			local cmd = L.invBuildDrop(m)
			validCommand(P, cmd, "drop")
			assert(cmd.id == "a" and cmd.rev == 99 and cmd.n == nil, "whole stack: no n")
		end,
	},
	{
		name = "g4 every planned command passes InventoryProtocol.validateCommand (sweep)",
		run = function(s)
			local L, P = s.layout, s.protocol
			local stacks = {
				stack("s1", "wood", 0, 0, 1, 1, false, 5),
				stack("s2", "wood", 2, 0, 2, 1, false, 5),
				stack("s3", "plank", 0, 2, 1, 3, true, 5),
				stack("s4", "stone", 6, 4, 2, 2, false, 5),
			}
			local planned = 0
			for _, sel in ipairs(stacks) do
				for _, rot in ipairs({ false, true }) do
					for cy = 0, 5 do
						for cx = 0, 9 do
							local m = model(L, stacks, 2 ^ 40)
							m.selectedId = sel.instanceId
							m.pendingRot = false
							if rot then
								L.invToggleRotate(m)
							end
							local plan = L.invPlan(m, cx, cy)
							if plan.cmd then
								planned += 1
								local clean = P.validateCommand(plan.cmd)
								assert(
									clean ~= nil,
									"invalid command " .. tostring(plan.cmd.op) .. " at " .. cx .. "," .. cy
								)
								assert(plan.kind == plan.cmd.op, "plan kind equals op")
							end
						end
					end
				end
			end
			assert(planned > 100, "the sweep produced commands")
		end,
	},
	{
		name = "g4 view model never plans outside the grid or onto other stacks",
		run = function(s)
			local L = s.layout
			local stacks = {
				stack("a", "wood", 0, 0, 3, 2),
				stack("b", "stone", 5, 3, 2, 2),
				stack("c", "plank", 9, 5, 1, 1),
			}
			for _, sel in ipairs(stacks) do
				for cy = 0, 5 do
					for cx = 0, 9 do
						local m = model(L, stacks)
						m.selectedId = sel.instanceId
						local plan = L.invPlan(m, cx, cy)
						if plan.kind == "move" then
							assert(
								L.fitsPreview(
									stacks,
									10,
									6,
									plan.rect.x,
									plan.rect.y,
									plan.rect.w,
									plan.rect.h,
									sel.instanceId
								),
								"a planned move fits"
							)
						end
					end
				end
			end
		end,
	},
	{
		name = "g4 source guards: client module and hook",
		run = function(s)
			local text = s.read(CLIENT)
			assert(has(text, "ReplicatedStorage:FindFirstChild(REMOTE_NAME, true)"), "FindFirstChild lookup")
			assert(has(text, "DescendantAdded"), "waits through DescendantAdded")
			assert(
				not has(text, "WaitForChild(REMOTE_NAME") and not has(text, 'WaitForChild("InventoryCommand"'),
				"no wait for the remote"
			)
			assert(has(text, "Protocol.validateServerMessage(raw)"), "every server message is validated")
			assert(has(text, "Protocol.validateCommand(cmd)"), "every command is validated before sending")
			assert(has(text, "UiLayout.throttleTake"), "client throttle")
			assert(has(text, "Enum.KeyCode.T") and has(text, "Enum.KeyCode.Q"), "rotate T, drop Q")
			assert(not has(text, "KeyCode.R"), "R belongs to the hotbar")
			assert(not has(text, "UIDragDetector"), "no UIDragDetector")
			assert(
				not has(text, "RunService") and not has(text, "Heartbeat") and not has(text, "RenderStepped"),
				"no per-frame work"
			)
			assert(
				not has(text, "SetAsync") and not has(text, "UpdateAsync") and not has(text, "RemoveAsync"),
				"no datastore"
			)
			assert(not has(text, 'Instance.new("RemoteEvent")'), "the client creates no remote")
			assert(
				has(text, "UiLayout.invClick") and has(text, "UiLayout.invApplySnapshot"),
				"logic comes from UiLayout"
			)
			-- Valid classes and enums only (nothing renders in Lune; a typo would only fail in Studio).
			local classes = {
				Frame = true,
				TextLabel = true,
				TextButton = true,
				UICorner = true,
			}
			local enums = {
				Font = true,
				KeyCode = true,
				PreferredInput = true, -- touch layout choice (Touch only)
				TextXAlignment = true,
				TextTruncate = true, -- the info hint ends in "..." before the capacity bar
			}
			local seen = 0
			for name in string.gmatch(text, 'Instance%.new%("(%w+)"') do
				seen += 1
				assert(classes[name], "class not on the allowlist: " .. name)
			end
			for name in string.gmatch(text, "Enum%.(%w+)%.") do
				seen += 1
				assert(enums[name], "enum not on the allowlist: " .. name)
			end
			assert(seen >= 15, "the scan found the Instance and enum uses")
			local client = s.read("src/client/EldoriaClient.client.luau")
			assert(has(client, 'WaitForChild("EldoriaInventoryGrid", 10)'), "hook loads with a timeout")
			assert(
				has(client, "invGridCtl.hasSnapshot()"),
				"count list stays the fallback until a snapshot exists"
			)
		end,
	},
	{
		name = "g4b loot model: apply, malformed ignored, close only on lootClosed",
		run = function(s)
			local L = s.layout
			local m = L.lootNewModel()
			local msg = {
				t = "loot",
				bagId = 3,
				rev = 9,
				items = {
					{ itemId = "Wood", count = 4, w = 1, h = 1 },
					{ itemId = "IronSword", count = 1, w = 2, h = 4 },
				},
			}
			check(L.lootApply(m, msg) and m.open and m.bagId == 3 and #m.items == 2)
			local bad: { any } = {
				{ t = "loot", bagId = 0, rev = 1, items = {} },
				{ t = "loot", bagId = 1.5, rev = 1, items = {} },
				{ t = "loot", bagId = 3, rev = 1 },
				{ t = "loot", bagId = 3, rev = 1, items = { { itemId = "", count = 1, w = 1, h = 1 } } },
				{ t = "loot", bagId = 3, rev = 1, items = { { itemId = "A", count = 0, w = 1, h = 1 } } },
				{ t = "loot", bagId = 3, rev = 1, items = { { itemId = "A", count = 1, w = 1 } } },
				{ t = "snapshot", bagId = 3, rev = 1, items = {} },
				"loot",
			}
			for _, b in ipairs(bad) do
				check(not L.lootApply(m, b), "malformed loot ignored")
			end
			check(#m.items == 2 and m.bagId == 3, "state unchanged by malformed messages")
			check(not L.lootApplyClosed(m, { t = "lootClosed", bagId = 4 }), "other bag does not close")
			check(not L.lootApplyClosed(m, { t = "lootClosed" }) and m.open)
			local close = L.lootCloseCmd(m)
			validCommand(s.protocol, close, "lootClose")
			check(close.bagId == 3 and m.open and m.closing, "close is pending, window stays")
			check(L.lootTakeCmd(m, 1) == nil and L.lootTakeAllCmd(m) == nil, "no takes while closing")
			check(L.lootView(m, {}, true).status == "Closing...", "pending status shown")
			check(L.lootCloseCmd(m) ~= nil, "a second close resends")
			check(L.lootApply(m, msg) and m.closing, "a push for the same bag keeps the pending close")
			check(L.lootApplyClosed(m, { t = "lootClosed", bagId = 3 }) and not m.open and not m.closing)
			check(L.lootCloseCmd(m) == nil, "nothing to close")
		end,
	},
	{
		name = "g4b loot commands: whole-entry lootTake has no n or rev, take all, protocol-valid",
		run = function(s)
			local L = s.layout
			local m = L.lootNewModel()
			check(L.lootTakeCmd(m, 1) == nil and L.lootTakeAllCmd(m) == nil, "closed sends nothing")
			L.lootApply(m, {
				t = "loot",
				bagId = 12,
				rev = 1,
				items = {
					{ itemId = "Wood", count = 4, w = 1, h = 1 },
					{ itemId = "Stone", count = 2, w = 1, h = 1 },
				},
			})
			local take = L.lootTakeCmd(m, 2)
			validCommand(s.protocol, take, "lootTake")
			check(take.bagId == 12 and take.itemId == "Stone" and take.n == nil and take.rev == nil)
			check(L.lootTakeCmd(m, 3) == nil and L.lootTakeCmd(m, 0) == nil and L.lootTakeCmd(m, "1") == nil)
			local all = L.lootTakeAllCmd(m)
			validCommand(s.protocol, all, "lootTakeAll")
			check(all.bagId == 12 and all.n == nil and all.rev == nil)
			L.lootApply(m, { t = "loot", bagId = 12, rev = 2, items = {} })
			check(L.lootTakeAllCmd(m) == nil, "empty container: nothing to take")
			check(L.lootView(m, {}, true).status == "Empty")
		end,
	},
	{
		name = "loot single take: plain click sends no n, Shift-click / right-click / [1] send n=1, valid",
		run = function(s)
			local L = s.layout
			local m = L.lootNewModel()
			check(L.lootClickCmd(m, 1, true) == nil and L.lootTakeCmd(m, 1, 1) == nil, "closed sends nothing")
			L.lootApply(m, {
				t = "loot",
				bagId = 12,
				rev = 1,
				items = {
					{ itemId = "Wood", count = 5, w = 1, h = 1 },
					{ itemId = "IronSword", count = 1, w = 2, h = 4 },
				},
			})
			local plain = L.lootClickCmd(m, 1, false)
			validCommand(s.protocol, plain, "lootTake")
			check(plain.itemId == "Wood" and plain.n == nil and plain.rev == nil, "plain click: whole entry")
			local shift = L.lootClickCmd(m, 1, true)
			validCommand(s.protocol, shift, "lootTake")
			check(shift.itemId == "Wood" and shift.n == 1 and shift.rev == nil, "Shift-click: exactly one")
			local one = L.lootTakeCmd(m, 1, 1) -- right-click and the [1] button
			validCommand(s.protocol, one, "lootTake")
			check(one.n == 1 and one.bagId == 12, "[1]: exactly one")
			local okCmd = s.protocol.validateCommand(one)
			check(okCmd.n == 1, "n survives validation")
			-- only n = 1 is built by the UI; anything else sends nothing
			for _, bad in { 0, 2, -1, 1.5, 0 / 0, "1", true } :: { any } do
				check(L.lootTakeCmd(m, 1, bad) == nil, "UI builds only n = 1: " .. tostring(bad))
			end
			check(L.lootTakeCmd(m, 3, 1) == nil and L.lootClickCmd(m, 0, true) == nil, "bad index")
			-- a single unit entry: the take-one button is hidden, Shift-click still takes the one unit
			check(
				L.lootShowTakeOne(m.items[1]) and not L.lootShowTakeOne(m.items[2]),
				"[1] only for count > 1"
			)
			check(not L.lootShowTakeOne(nil) and not L.lootShowTakeOne({ count = 0 / 0 }), "bad item")
			check(L.lootClickCmd(m, 2, true).n == 1, "Shift-click on a single unit")
			-- closing blocks every take path
			L.lootCloseCmd(m)
			check(
				L.lootClickCmd(m, 1, false) == nil and L.lootClickCmd(m, 1, true) == nil,
				"closing: no take"
			)
			check(L.lootTakeCmd(m, 1, 1) == nil, "closing: no take one")
			check(
				type(L.LOOT_TAKE_HINT) == "string" and string.find(L.LOOT_TAKE_HINT, "Shift", 1, true) ~= nil
			)
		end,
	},
	{
		name = "g4b take-all hint: starter tools count as empty, view states",
		run = function(s)
			local L = s.layout
			check(L.lootTakeAllHint({}), "empty inventory")
			check(
				L.lootTakeAllHint({
					stack("a", "OldSword", 0, 0, 2, 4),
					stack("b", "StoneAxe", 2, 0, 2, 3),
					stack("c", "StonePickaxe", 4, 0, 2, 3),
				}),
				"starter kit only"
			)
			check(
				not L.lootTakeAllHint({ stack("a", "OldSword", 0, 0, 2, 4), stack("d", "Wood", 2, 0, 1, 1) })
			)
			check(not L.lootTakeAllHint(nil) and not L.lootTakeAllHint({ 5 }), "bad input is not a hint")
			local m = L.lootNewModel()
			check(not L.lootView(m, {}, true).open)
			L.lootApply(
				m,
				{ t = "loot", bagId = 1, rev = 1, items = { { itemId = "Wood", count = 1, w = 1, h = 1 } } }
			)
			local v = L.lootView(m, {}, true)
			check(v.open and v.canTake and v.takeAllEnabled and v.entries == 1 and v.status == "")
			check(not L.lootView(m, {}, false).takeAllEnabled, "no snapshot: no hint")
			check(not L.lootView(m, { stack("d", "Wood", 0, 0, 1, 1) }, true).takeAllEnabled)
			check(
				L.lootView(m, { stack("d", "Wood", 0, 0, 1, 1) }, true).canTake,
				"single takes stay possible"
			)
		end,
	},
	{
		name = "loot drag: dragStarted threshold, pointInRect edges, bad input",
		run = function(s)
			local L = s.layout
			check(
				not L.dragStarted(10, 10, 10, 10, 6) and not L.dragStarted(10, 10, 13, 13, 6),
				"below threshold"
			)
			check(
				L.dragStarted(10, 10, 16, 10, 6) and L.dragStarted(10, 10, 10, 4, 6),
				"exactly at threshold"
			)
			check(L.dragStarted(0, 0, 30, 40, 6), "far away")
			check(not L.dragStarted(0 / 0, 0, 9, 9, 6) and not L.dragStarted(0, 0, 9, 9, "6"), "bad input")
			check(not L.dragStarted(0, 0, 9, 9, -1) and not L.dragStarted(nil, 0, 9, 9, 6), "bad threshold")
			local r = { x = 10, y = 20, w = 100, h = 50 }
			check(L.pointInRect(10, 20, r) and L.pointInRect(109, 69, r), "inside, left/top inclusive")
			check(not L.pointInRect(110, 30, r) and not L.pointInRect(50, 70, r), "right/bottom exclusive")
			check(not L.pointInRect(9, 30, r) and not L.pointInRect(50, 19, r), "outside")
			check(not L.pointInRect(50, 30, nil) and not L.pointInRect(50, 30, { x = 0 }), "bad rect")
			check(not L.pointInRect(0 / 0, 30, r) and not L.pointInRect("5", 30, r), "bad point")
		end,
	},
	{
		name = "loot drag: lootDropCmd uses captured ids, current index and server count, valid",
		run = function(s)
			local L = s.layout
			local m = L.lootNewModel()
			check(L.lootDropCmd(m, 12, "Wood", 5, true, false) == nil, "closed sends nothing")
			L.lootApply(m, {
				t = "loot",
				bagId = 12,
				rev = 1,
				items = {
					{ itemId = "Wood", count = 5, w = 1, h = 1 },
					{ itemId = "IronSword", count = 1, w = 2, h = 4 },
				},
			})
			local plain = L.lootDropCmd(m, 12, "Wood", 5, true, false)
			validCommand(s.protocol, plain, "lootTake")
			check(plain.itemId == "Wood" and plain.n == nil and plain.bagId == 12, "plain drop: whole entry")
			local shift = L.lootDropCmd(m, 12, "Wood", 5, true, true)
			validCommand(s.protocol, shift, "lootTake")
			check(shift.itemId == "Wood" and shift.n == 1, "Shift drop: exactly one")
			check(L.lootDropCmd(m, 12, "Wood", 5, false, false) == nil, "not on the own inventory")
			check(L.lootDropCmd(m, 12, "Wood", 5, nil, false) == nil, "unknown target")
			check(L.lootDropCmd(m, 13, "Wood", 5, true, false) == nil, "other bag")
			check(L.lootDropCmd(m, nil, "Wood", 5, true, false) == nil, "no bag")
			check(L.lootDropCmd(m, 12, "Stone", 1, true, false) == nil, "entry gone")
			check(L.lootDropCmd(m, 12, 7, 1, true, false) == nil, "bad item id")
			check(L.lootDropCmd(m, 12, "Wood", 0, true, true) == nil, "Shift needs a positive captured count")
			check(L.lootDropCmd(m, 12, "Wood", nil, true, true) == nil, "Shift without captured count")
			-- the list was re-sent while dragging: the entry moved to another index, the id still finds it
			L.lootApply(m, {
				t = "loot",
				bagId = 12,
				rev = 2,
				items = {
					{ itemId = "IronSword", count = 1, w = 2, h = 4 },
					{ itemId = "Wood", count = 2, w = 1, h = 1 },
				},
			})
			local moved = L.lootDropCmd(m, 12, "Wood", 5, true, false)
			check(moved ~= nil and moved.itemId == "Wood" and moved.n == nil, "current index by itemId")
			check(L.lootDropCmd(m, 12, "Wood", 5, true, true).n == 1, "Shift after a re-send")
			-- a different bag replaced the window: the captured bag no longer matches
			L.lootApply(
				m,
				{ t = "loot", bagId = 14, rev = 1, items = { { itemId = "Wood", count = 1, w = 1, h = 1 } } }
			)
			check(L.lootDropCmd(m, 12, "Wood", 5, true, false) == nil, "bag changed")
			check(L.lootDropCmd(m, 14, "Wood", 1, true, false) ~= nil, "new bag works")
			-- closing blocks the drop
			L.lootCloseCmd(m)
			check(
				L.lootDropCmd(m, 14, "Wood", 1, true, false) == nil
					and L.lootDropCmd(m, 14, "Wood", 1, true, true) == nil,
				"closing: no drop"
			)
		end,
	},
	{
		name = "loot window position: centred, clears the grid, clamped (1366x768, 1280x720)",
		run = function(s)
			local L = s.layout
			check(L.lootPanelX(1920, 557, 0, false) == (1920 - 557) / 2, "centred without the grid")
			check(
				L.lootPanelX(1920, 557, 576, true) == (1920 - 557) / 2,
				"wide screen: no overlap, stays centred"
			)
			for _, w in { 1366, 1280 } :: { number } do
				local x = L.lootPanelX(w, 613, 573, true)
				check(x >= 573 + 16, "clears the grid by the margin at " .. w)
				check(x + 613 <= w, "inside the screen at " .. w)
			end
			check(L.lootPanelX(1366, 557, 576, true) == 592, "right of the grid at 1366")
			check(L.lootPanelX(1280, 557, 576, true) == 592, "right of the grid at 1280")
			check(L.lootPanelX(1000, 557, 576, true) == 443, "clamped to the right edge")
			check(L.lootPanelX(400, 557, 100, true) == 0, "too narrow: clamped to 0")
			check(L.lootPanelX(1366, 557, 576, false) == (1366 - 557) / 2, "hidden grid: centred")
			check(L.lootPanelX(0 / 0, 557, 576, true) == 0, "bad input")
		end,
	},
	{
		name = "small screens: compactView and fitScale (801x355, 667x317, 1280x720, bad input)",
		run = function(s)
			local L = s.layout
			check(L.compactView(801, 355) == true, "801x355 is compact")
			check(L.compactView(667, 317) == true, "667x317 is compact")
			check(L.compactView(1280, 720) == false, "1280x720 is desktop")
			check(L.compactView(1920, 1080) == false, "1920x1080 is desktop")
			check(L.compactView(1280, 559) == true, "short view is compact")
			check(L.compactView(899, 720) == true, "narrow view is compact")
			check(L.compactView(900, 560) == false, "900x560 is desktop")
			check(L.compactView(0 / 0, 355) == false, "NaN width")
			check(L.compactView(801, math.huge) == false, "inf height")
			check(L.compactView("801" :: any, 355) == false, "string width")
			check(L.compactView(nil :: any, nil :: any) == false, "nil")
			local sc = L.fitScale(801 - 16 - 300 - 20, 355 - 16, 560, 420)
			check(sc > 0 and sc <= 1, "scale in (0, 1]")
			check(math.abs(sc - (339 / 420)) < 1e-9, "height limits the scale")
			check(L.fitScale(2000, 2000, 560, 420) == 1, "never enlarges")
			check(L.fitScale(100, 1000, 500, 100) == 0.2, "width limits the scale")
			check(L.fitScale(-5, 100, 500, 100) == 0.1, "no room: smallest scale")
			check(L.fitScale(0 / 0, 100, 500, 100) == 1, "NaN: unchanged")
			check(L.fitScale(100, 100, 0, 100) == 1, "zero panel: unchanged")
			check(L.fitScale(100, 100, "x" :: any, 100) == 1, "string: unchanged")
			check(L.fitScale(math.huge, 100, 500, 100) == 1, "inf: unchanged")
		end,
	},
	{
		name = "touch: touchButtonHeight is the fixed point (801x355, 667x317, 1024x768, degenerate input)",
		run = function(s)
			local L = s.layout
			local function onScreen(
				viewW: number,
				viewH: number,
				panelW: number,
				baseH: number,
				h: number
			): number
				return h * L.fitScale(viewW - 16, viewH - 16, panelW, baseH + h)
			end
			local h1 = L.touchButtonHeight(801, 355, 557, 400, 48)
			check(h1 ~= nil and h1 >= 48, "801x355 has a solution")
			check(onScreen(801, 355, 557, 400, h1 :: number) >= 47.5, "801x355: button about 48 px on screen")
			local h2 = L.touchButtonHeight(667, 317, 557, 400, 48)
			check(h2 ~= nil and h2 > 48 and h2 < 120, "667x317: taller design height")
			check(onScreen(667, 317, 557, 400, h2 :: number) >= 47.5, "667x317: button about 48 px on screen")
			check(L.touchButtonHeight(1024, 768, 557, 400, 48) == 48, "room enough: no growth")
			check(L.touchButtonHeight(667, 64, 557, 400, 48) == nil, "available height <= 48: no solution")
			check(L.touchButtonHeight(667, 317, 0, 400, 48) == nil, "zero panel width")
			check(L.touchButtonHeight(0 / 0, 317, 557, 200, 48) == nil, "NaN")
			check(L.touchButtonHeight("x" :: any, 317, 557, 200, 48) == nil, "string")
			check(L.touchButtonHeight(667, 317, 557, -1, 48) == nil, "negative base height")
			check(L.touchButtonHeight(667, 317, 557, 400, 0) == nil, "zero minimum")
			check(L.touchButtonHeight(667, 66, 557, 400, 48) == nil, "slow convergence: gives up, no hang")
		end,
	},
	{
		name = "g4b lootPack: entries by footprint, no overlap, clamped",
		run = function(s)
			local L = s.layout
			local items = {
				{ itemId = "A", count = 1, w = 2, h = 4 },
				{ itemId = "B", count = 1, w = 1, h = 1 },
				{ itemId = "C", count = 1, w = 3, h = 2 },
				{ itemId = "D", count = 1, w = 9, h = 1 },
			}
			local placed, rows = L.lootPack(items, 4)
			check(#placed == 4 and rows >= 4)
			local taken: { [string]: boolean } = {}
			for _, p in ipairs(placed) do
				check(p.x >= 0 and p.x + p.w <= 4, "inside the columns")
				for dy = 0, p.h - 1 do
					for dx = 0, p.w - 1 do
						local key = (p.x + dx) .. "," .. (p.y + dy)
						check(not taken[key], "cells do not overlap")
						taken[key] = true
					end
				end
			end
			check(
				placed[1].x == 0 and placed[1].y == 0 and placed[2].x == 2 and placed[2].y == 0,
				"first fit"
			)
			check(placed[4].w == 4, "too wide entry is clamped to the columns")
			local none, r0 = L.lootPack({}, 6)
			check(#none == 0 and r0 == 0)
			local junk, r1 = L.lootPack("x", 6)
			check(#junk == 0 and r1 == 0)
			local one = L.lootPack({ { itemId = "A", count = 1, w = 1, h = 1 } }, 0 / 0)
			check(#one == 1, "bad column count falls back to 1")
		end,
	},
	{
		name = "g4b lootRejectText: texts, other codes fall back",
		run = function(s)
			local L = s.layout
			check(L.lootRejectText("full") == "Inventory full")
			check(L.lootRejectText("not_found") == "Item is gone")
			check(L.lootRejectText("out_of_range") == "Too far away")
			check(L.lootRejectText("rate_limited") == "Slow down")
			check(L.lootRejectText("not_allowed") == "Not allowed")
			check(
				L.lootRejectText("stale") == nil
					and L.lootRejectText("busy") == nil
					and L.lootRejectText(7) == nil
			)
		end,
	},
	{
		name = "g4b source guards: one consumer, loot panel wiring, close paths",
		run = function(s)
			local grid = s.read("src/client/EldoriaInventoryGrid.luau")
			local panel = s.read("src/client/EldoriaLootPanel.luau")
			assert(not has(panel, "OnClientEvent"), "the loot panel has no second listener")
			local _, n = string.gsub(grid, "OnClientEvent:Connect", "")
			assert(n == 1, "exactly one OnClientEvent consumer in the grid module")
			assert(not has(panel, "FireServer") and not has(panel, 'Instance.new("RemoteEvent")'), "guard")
			assert(has(grid, "lootPanel.onLoot(msg)") and has(grid, "lootPanel.onLootClosed(msg)"), "guard")
			assert(has(grid, "lootPanel.onOwnModel(model)") and has(grid, "validateServerMessage"), "guard")
			assert(has(grid, "model.hasSnapshot and rootFrame ~= nil"), "hasSnapshot guard")
			assert(has(grid, "Enum.KeyCode.Escape") and has(grid, "Close [Esc]"), "grid Close and Escape")
			assert(has(panel, "Enum.KeyCode.Escape") and has(panel, "UiLayout.lootCloseCmd"), "guard")
			assert(has(panel, "UiLayout.lootTakeCmd") and has(panel, "UiLayout.lootTakeAllCmd"), "guard")
			-- single take: Shift via IsKeyDown only, right-click, the [1] button above the entry
			assert(has(panel, "UiLayout.lootClickCmd(model, index, shift)"), "click uses lootClickCmd")
			assert(
				has(panel, "IsKeyDown(Enum.KeyCode.LeftShift)")
					and has(panel, "IsKeyDown(Enum.KeyCode.RightShift)"),
				"Shift detection"
			)
			assert(
				has(panel, "MouseButton2Click") and has(panel, "UiLayout.lootTakeCmd(model, index, 1)"),
				"guard"
			)
			assert(has(panel, "UiLayout.lootShowTakeOne(it)") and has(panel, "one.ZIndex = 5"), "[1] above")
			assert(has(panel, "UiLayout.LOOT_TAKE_HINT"), "hint shown")
			-- drag and drop: pure decisions, no UIDragDetector, polling only inside the drag, always cleaned up
			assert(not has(panel, "UIDragDetector"), "no UIDragDetector")
			assert(
				has(panel, "UiLayout.lootDropCmd(") and has(panel, "UiLayout.dragStarted("),
				"drag decisions"
			)
			assert(has(panel, "UiLayout.pointInRect(") and has(panel, "UserInputService.InputEnded"), "guard")
			assert(has(panel, "GetMouseLocation()") and has(panel, "GetGuiInset()"), "pointer minus inset")
			local _, rs = string.gsub(panel, "RenderStepped:Connect", "")
			assert(rs == 1 and not has(panel, "Heartbeat"), "one per-frame connection, scoped to the drag")
			local cancel = string.match(panel, "\n\tfunction cancelDrag%(%).-\n\tend\n") -- forward-declared local
			assert(
				cancel and has(cancel, "d.conn:Disconnect()") and has(cancel, "d.ghost:Destroy()"),
				"cleanup"
			)
			local function body(name: string): string
				return string.match(panel, "function controller%." .. name .. "%(.-\n\tend\n") or ""
			end
			assert(has(body("close"), "cancelDrag()"), "close/Escape cancels the drag")
			assert(has(body("onLootClosed"), "cancelDrag()"), "lootClosed cancels the drag")
			assert(has(body("onLoot"), "cancelDrag()"), "bag change cancels the drag")
			assert(has(body("destroy"), "cancelDrag()"), "destroy cancels the drag")
			assert(
				has(panel, "UserInputService.InputEnded:Connect(function(input)"),
				"release not gated on processed"
			)
			assert(
				has(panel, "dragReleasedAt = os.clock()")
					and has(panel, "os.clock() - dragReleasedAt < CLICK_AFTER_DRAG")
					and not has(panel, "dragged = true"),
				"click after a drag is ignored"
			)
			assert(
				has(panel, "onLootClosed") and not has(panel, "rootFrame.Visible = false"),
				"closes via server"
			)
			assert(not has(panel, "rbxassetid") and not has(panel, "SetAsync"), "no asset ids or datastore")
			local classes = {
				Frame = true,
				TextLabel = true,
				TextButton = true,
				ScrollingFrame = true,
				UICorner = true,
				UIScale = true, -- small screens: the window is fitted into the view
			}
			-- UserInputType: the drag starts and ends on MouseButton1 only (touch stays tap-only)
			local enums = {
				Font = true,
				KeyCode = true,
				PreferredInput = true, -- touch layout choice (Touch only)
				TextXAlignment = true,
				UserInputType = true,
			}
			local seen = 0
			for name in string.gmatch(panel, 'Instance%.new%("(%w+)"') do
				seen += 1
				assert(classes[name], "class not on the allowlist: " .. name)
			end
			for name in string.gmatch(panel, "Enum%.(%w+)%.") do
				seen += 1
				assert(enums[name], "enum not on the allowlist: " .. name)
			end
			assert(seen >= 10, "the scan found the Instance and enum uses")
			local doc = s.read("docs/UI-DESIGN.md")
			assert(has(doc, "557 x 429") and has(doc, "51 px"), "UI-DESIGN numbers corrected")
		end,
	},
	{
		name = "s4a invApplySnapshot keeps a whitelisted equipment copy; absent is {}",
		run = function(s)
			local L = s.layout
			local m = L.invNewModel()
			check(type(m.equipment) == "table" and #m.equipment == 0, "new model has no equipment")
			check(L.invApplySnapshot(m, snap(1, {})))
			check(type(m.equipment) == "table" and #m.equipment == 0, "absent equipment = {}")
			local raw: { any } = {
				{ slot = "head", instanceId = "i1", itemId = "LeatherCap", extras = { secret = 1 } },
				{ slot = "chest", instanceId = "i2", itemId = "LeatherJerkin" },
			}
			local withEq: any = snap(2, {})
			withEq.equipment = raw
			check(L.invApplySnapshot(m, withEq))
			check(
				#m.equipment == 2
					and m.equipment[1].slot == "head"
					and m.equipment[2].itemId == "LeatherJerkin"
			)
			check(m.equipment[1].extras == nil, "unknown fields are not copied")
			check(m.equipment[1] ~= raw[1], "deep copy, not the same table")
			local bad: any = snap(3, {})
			local badList: { any } = {
				{ slot = "head", instanceId = "i1", itemId = "LeatherCap" },
				{ slot = 5, instanceId = "i2", itemId = "x" },
				{ slot = "legs", instanceId = "i3" },
				"junk",
				{ slot = "feet", instanceId = "i4", itemId = "TravelBoots" },
			}
			bad.equipment = badList
			check(L.invApplySnapshot(m, bad))
			check(#m.equipment == 2 and m.equipment[2].slot == "feet", "bad entries dropped")
			local dropped: any = snap(4, {})
			dropped.equipment = "nope"
			check(L.invApplySnapshot(m, dropped))
			check(#m.equipment == 0, "non-table equipment = {}")
			check(
				L.invApplySnapshot(m, snap(5, {})) and #m.equipment == 0,
				"later snapshot without it clears"
			)
		end,
	},
	{
		name = "slice2 capacitySummary: empty, partial, multi-cell, rotated, warning, full, bad input",
		run = function(s)
			local L = s.layout
			local e = L.capacitySummary({}, 10, 6)
			check(e.used == 0 and e.total == 60 and e.fraction == 0 and e.level == "normal", "empty")
			check(e.text == "0 / 60", "empty text")
			local part = L.capacitySummary(
				{ stack("a", "Wood", 0, 0, 1, 1), stack("b", "IronSword", 1, 0, 1, 3) },
				10,
				6
			)
			check(
				part.used == 4 and part.total == 60 and part.level == "normal",
				"multi-cell counts all cells"
			)
			check(part.text == "4 / 60", "partial text")
			local rot = L.capacitySummary({ stack("a", "IronSword", 0, 0, 3, 1, true) }, 10, 6)
			check(rot.used == 3, "rotated stack uses its effective footprint, not swapped again")
			local warn = L.capacitySummary({ stack("a", "Big", 0, 0, 4, 2) }, 5, 2)
			check(warn.used == 8 and warn.fraction == 0.8 and warn.level == "warning", "80% is warning")
			check(
				L.capacitySummary({ stack("a", "Big", 0, 0, 3, 2) }, 5, 2).level == "normal",
				"60% is normal"
			)
			local full = L.capacitySummary({ stack("a", "Big", 0, 0, 5, 2) }, 5, 2)
			check(full.used == 10 and full.fraction == 1 and full.level == "full", "100% is full")
			check(full.text == "FULL 10 / 10", "full text readable without colour")
			check(
				L.capacitySummary({ stack("a", "Big", 0, 0, 9, 9) }, 5, 2).used == 10,
				"used capped at total"
			)
			-- Distinct covered cells: overlap counts once, out-of-bounds parts are clipped.
			local overlap =
				L.capacitySummary({ stack("a", "Big", 0, 0, 3, 2), stack("b", "Big", 1, 0, 3, 2) }, 10, 6)
			check(overlap.used == 8, "two overlapping 3x2 stacks cover 8 distinct cells, not 12")
			check(
				L.capacitySummary({ stack("a", "Wood", 0, 0, 1, 1), stack("b", "Wood", 0, 0, 1, 1) }, 10, 6).used
					== 1,
				"stacks on the same cell count once"
			)
			check(
				L.capacitySummary({ stack("a", "Big", 4, 0, 3, 2) }, 5, 2).used == 2,
				"right edge: only the 1x2 inside the grid counts"
			)
			check(
				L.capacitySummary({ stack("a", "Big", -2, -1, 3, 3) }, 5, 3).used == 2,
				"negative origin: only the 1x2 inside counts"
			)
			check(
				L.capacitySummary({ stack("a", "Big", 7, 0, 2, 2), stack("b", "Big", 0, 9, 2, 2) }, 5, 2).used
					== 0,
				"fully outside the grid counts 0"
			)
			check(
				L.capacitySummary({ stack("a", "Big", 0, 0, 2, 2), stack("b", "Big", 1, 1, 9, 9) }, 3, 3).used
					== 7,
				"overlap plus clipping together (4 + 4 - 1 shared)"
			)
			check(
				L.capacitySummary({ { w = 2, h = 2 }, { x = 0.5, y = 0, w = 1, h = 1 } } :: { any }, 5, 2).used
					== 0,
				"missing or fractional position covers 0"
			)
			local bad = L.capacitySummary(
				{ { w = 0 / 0, h = 2 }, { w = math.huge, h = 1 }, "x", { w = 2.5, h = 1 } } :: { any },
				5,
				2
			)
			check(bad.used == 0 and bad.level == "normal", "non-finite or fractional sizes count 0")
			for _, junk in ipairs({ 0 / 0, math.huge, -3, 0, 2.5 }) do
				local r = L.capacitySummary({ stack("a", "Wood", 0, 0, 1, 1) }, junk, 6)
				check(r.total == 0 and r.used == 0 and r.fraction == 0 and r.level == "normal", "bad cols")
			end
			check(L.capacitySummary(nil, 10, 6).used == 0, "nil stacks")
			check(L.capacitySummary("x", "y", nil).total == 0, "non-number grid")
		end,
	},
	{
		name = "slice3a characterWindowLayout: pure geometry, unknown slots, duplicates, bad input",
		run = function(s)
			local L = s.layout
			local extra = { headerH = 28, footerH = 22, figureGap = 8 }
			local function cellOf(slot: any, col: any, row: any): any
				return { slot = slot, col = col, row = row, label = "x" }
			end
			-- Made-up slot names: the function knows no slot, only columns and rows.
			local win = L.characterWindowLayout({
				cellOf("a", 1, 1),
				cellOf("b", 1, 2),
				cellOf("c", 2, 1),
				cellOf("d", 2, 2),
				cellOf("e", 2, 3),
			}, 190, 300, 56, 6, 10, extra)
			check(#win.cells == 5 and win.w == 338, "five cells, width 338")
			check(
				win.columnH == 3 * 56 + 2 * 6 and win.h == 28 + 10 + 300 + 22 + 10,
				"figure taller than 3 cells"
			)
			check(
				win.figure.x == 74 and win.figure.w == 190 and win.figure.y == 38,
				"figure between the columns"
			)
			local byslot: { [string]: any } = {}
			for _, c in ipairs(win.cells) do
				byslot[c.slot] = c
			end
			check(
				byslot.a.x == 10 and byslot.a.y == 38 and byslot.b.y == 38 + 62,
				"left column x and row step"
			)
			check(byslot.c.x == 338 - 10 - 56 and byslot.e.y == 38 + 2 * 62, "right column mirrors it")
			-- A tall column (5 cells = 304) beats a shorter figure (300) and the figure is centred in the body.
			local tall = L.characterWindowLayout(
				{ cellOf("a", 1, 1), cellOf("b", 2, 1), cellOf("c", 2, 5) },
				190,
				300,
				56,
				6,
				10,
				extra
			)
			check(
				tall.columnH == 304 and tall.h == 28 + 10 + 304 + 22 + 10,
				"height covers the 5-cell column"
			)
			check(
				tall.figure.y == 38 + 2 and tall.footer.y == 38 + 304,
				"figure centred, footer under the body"
			)
			check(tall.footer.h == 22 and tall.footer.w == tall.w - 20 and tall.footer.x == 10, "footer rect")
			-- No cells: still a valid window around the figure.
			local none = L.characterWindowLayout({}, 190, 300, 56, 6, 10, extra)
			check(none.w == 338 and none.h == 28 + 10 + 300 + 22 + 10 and #none.cells == 0, "no cells")
			-- Unknown / malformed / repeated cells never throw and never overlap.
			local messy = L.characterWindowLayout(
				{
					cellOf("a", 1, 1),
					cellOf("a", 2, 1), -- repeated slot: first wins
					cellOf("b", 1, 1), -- same cell as a: slides to the next free row
					cellOf("c", 7, 2), -- col above 2: right column
					cellOf("", 1, 3),
					cellOf(5, 1, 3),
					cellOf("d", 1.5, 1),
					cellOf("e", 1, 0),
					cellOf("f", 1, 2.5),
					cellOf("g", 0 / 0, 1),
					cellOf("h", 1, math.huge),
					cellOf("i", 1, 65),
					"junk",
					false,
				} :: { any },
				190,
				300,
				56,
				6,
				10,
				extra
			)
			local slots: { [string]: any } = {}
			for _, c in ipairs(messy.cells) do
				check(slots[c.slot] == nil, "slot once: " .. c.slot)
				slots[c.slot] = c
			end
			check(#messy.cells == 3, "only a, b and c survive, found " .. #messy.cells)
			check(slots.a.row == 1 and slots.a.col == 1, "first a wins")
			check(slots.b.col == 1 and slots.b.row == 2, "b slides down")
			check(slots.c.col == 2 and slots.c.x == 338 - 10 - 56, "col 7 is the right column")
			-- Bad sizes and bad extra: an empty 0 x 0 layout, never an error.
			for _, bad in ipairs({ 0 / 0, math.huge, -1, "x" :: any }) do
				local r = L.characterWindowLayout({ cellOf("a", 1, 1) }, bad, 300, 56, 6, 10, extra)
				check(r.w == 0 and r.h == 0 and #r.cells == 0, "bad figure width " .. tostring(bad))
			end
			check(L.characterWindowLayout({}, 190, 300, 0, 6, 10, nil).w == 0, "zero cell size")
			check(L.characterWindowLayout({}, 190, 300, 56, -1, 10, nil).w == 0, "negative gap")
			check(L.characterWindowLayout({}, 190, 300, 56, 6, -2, nil).w == 0, "negative pad")
			check(#L.characterWindowLayout(nil, 190, 300, 56, 6, 10, nil).cells == 0, "nil cells")
			local plain = L.characterWindowLayout({ cellOf("a", 1, 1) }, 100, 100, 50, 4, 5, "nope")
			check(
				plain.w == 5 + 50 + 4 + 100 + 4 + 50 + 5 and plain.h == 5 + 100 + 5,
				"bad extra counts as defaults"
			)
			check(plain.figure.x == 5 + 50 + 4, "figure gap defaults to the cell gap")
		end,
	},
	{
		name = "slice2 capacity level tokens and source guard (kit.bar, no new connection)",
		run = function(s)
			local T = s.theme
			check(T ~= nil, "subject has theme")
			for _, level in ipairs({ "normal", "warning", "full" }) do
				local c = T.capacityColors[level]
				check(c ~= nil and #c == 3, "colour for " .. level)
				for _, ch in ipairs(c) do
					check(ch >= 0 and ch <= 255 and ch % 1 == 0, "valid channel")
				end
				check(T.capacityColor(level) == c, "capacityColor returns it")
			end
			check(T.capacityColor("bogus") == T.capacityColors.normal, "unknown -> normal")
			check(T.capacityColor(nil) == T.capacityColors.normal, "nil -> normal")
			check(T.capacityColors.warning ~= T.capacityColors.full, "levels differ")
			local grid = s.read(CLIENT)
			check(has(grid, "kit.bar("), "capacity bar uses kit.bar")
			check(has(grid, "UiLayout.capacitySummary("), "summary comes from the pure function")
			local _, conns = string.gsub(grid, ":Connect%(", "")
			-- 8 for pointer, buttons, keys, view and remote; 3 on the gamepad target of a cell (Activated, SelectionGained,
			-- SelectionLost), which end with the frame.
			check(conns == 11, "no new connection in the grid panel, found " .. conns)
			for _, signal in ipairs({ "Activated", "SelectionGained", "SelectionLost" }) do
				check(has(grid, "target." .. signal .. ":Connect("), "gamepad target: " .. signal)
			end
			check(
				has(grid, "hitLayer.Selectable = false") and has(grid, "target.ZIndex = 5"),
				"the hit layer keeps every pointer, the cells below it take the gamepad selection"
			)
			check(not has(grid, "RunService") and not has(grid, "TweenService"), "no frame loop or tween")
			check(not has(grid, "ImageLabel") and not has(grid, "UIScale"), "no images, no UIScale")
			check(
				has(grid, "infoLabel.TextTruncate = Enum.TextTruncate.AtEnd")
					and has(grid, "infoLabel.TextWrapped = false"),
				"the hint is one truncated line (cannot run into the capacity bar)"
			)
			local doc = s.read("docs/UI-DESIGN.md")
			check(has(doc, "557 x 429") and has(doc, "51 px"), "UI-DESIGN numbers intact")
		end,
	},
}

return cases
