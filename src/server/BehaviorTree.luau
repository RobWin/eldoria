--!strict
--[[
	BehaviorTree - the few nodes the enemy AI needs to carry out a decision (ADR 0026). Pure: no Roblox globals and no
	clock of its own; time is board.now, so tests use a fake clock.

	A tree is immutable and shared by all enemies. What one enemy has in progress lives in its context:
	  local context = BehaviorTree.start(tree, board)
	  BehaviorTree.tick(context) -> "success" | "failure" | "running"
	  BehaviorTree.stop(context)   halts what is running, each `halt` exactly once
	A sequence resumes at the child that was running. A guard is asked again on every tick.
]]

export type Status = "success" | "failure" | "running"
export type Node = { tick: (memory: any, board: any) -> Status, halt: (memory: any, board: any) -> () }
export type Context = { root: Node, board: any, memory: any }

local BehaviorTree = {}

-- Children one after the other until one does not succeed.
function BehaviorTree.sequence(children: { Node }): Node
	local node: any = {}
	function node.tick(memory: any, board: any): Status
		local index = memory[node] or 1
		while index <= #children do
			local status: Status = children[index].tick(memory, board)
			if status ~= "success" then
				memory[node] = if status == "running" then index else nil
				return status
			end
			index += 1
		end
		memory[node] = nil
		return "success"
	end
	function node.halt(memory: any, board: any)
		local index = memory[node]
		if index then
			memory[node] = nil
			children[index].halt(memory, board)
		end
	end
	return node
end

-- def.enter(board) and def.halt(board) are optional; def.tick(board) -> Status. halt runs only when a running action
-- is interrupted, not when it ends by itself.
function BehaviorTree.action(def: {
	enter: ((board: any) -> ())?,
	tick: (board: any) -> Status,
	halt: ((board: any) -> ())?,
}): Node
	local node: any = {}
	function node.tick(memory: any, board: any): Status
		if not memory[node] then
			memory[node] = true
			if def.enter then
				def.enter(board)
			end
		end
		local status: Status = def.tick(board)
		if status ~= "running" then
			memory[node] = nil
		end
		return status
	end
	function node.halt(memory: any, board: any)
		if memory[node] then
			memory[node] = nil
			if def.halt then
				def.halt(board)
			end
		end
	end
	return node
end

-- Runs for seconds(board), measured on board.now.
function BehaviorTree.wait(seconds: (board: any) -> number): Node
	local node: any = {}
	function node.tick(memory: any, board: any): Status
		if memory[node] == nil then
			memory[node] = board.now + seconds(board)
		end
		if board.now < memory[node] then
			return "running"
		end
		memory[node] = nil
		return "success"
	end
	function node.halt(memory: any, _board: any)
		memory[node] = nil
	end
	return node
end

-- Fails, and halts the child, as soon as check(board) is false.
function BehaviorTree.guard(check: (board: any) -> boolean, child: Node): Node
	local node: any = {}
	function node.tick(memory: any, board: any): Status
		if not check(board) then
			child.halt(memory, board)
			return "failure"
		end
		return child.tick(memory, board)
	end
	node.halt = child.halt
	return node
end

function BehaviorTree.start(root: Node, board: any): Context
	return { root = root, board = board, memory = {} }
end

function BehaviorTree.tick(context: Context): Status
	return context.root.tick(context.memory, context.board)
end

function BehaviorTree.stop(context: Context)
	context.root.halt(context.memory, context.board)
	table.clear(context.memory)
end

return BehaviorTree
