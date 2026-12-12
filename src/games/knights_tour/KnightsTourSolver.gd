@warning_ignore("integer_division")
class_name KnightsTourSolver
extends RefCounted

## Fast Warnsdorff-ordered Hamiltonian path solver for Knight's Tour cutout boards.
## Solves both generation checks and live remaining-path hints from mid-tour states.


static func solve_from_state(board: KnightsTourBoard, node_budget: int = 35000) -> Dictionary:
	if board == null:
		return { "solvable": false, "remaining_path": [], "explored": 0 }
	var total: int = board.active_count()
	if board.path.size() >= total:
		return { "solvable": true, "remaining_path": [], "explored": 0 }

	var n_cells: int = board.width * board.height
	var adj: Array = []
	adj.resize(n_cells)
	for sq in range(n_cells):
		var nbrs: Array[int] = []
		if board.is_valid_square(sq):
			var x: int = sq % board.width
			var y: int = sq / board.width
			for d in ChessConstants.KNIGHT_DIRS:
				var nx: int = x + d.x
				var ny: int = y + d.y
				if nx >= 0 and nx < board.width and ny >= 0 and ny < board.height:
					var nsq: int = ny * board.width + nx
					if board.is_valid_square(nsq):
						nbrs.append(nsq)
		adj[sq] = nbrs

	var visited_mask: int = 0
	for sq in board.path:
		visited_mask |= (1 << sq)

	var remaining_needed: int = total - board.path.size()
	var ctx := {
		"adj": adj,
		"valid_mask": board.valid_mask,
		"n_cells": n_cells,
		"budget": node_budget,
		"explored": 0,
		"remaining_path": [] as Array[int],
	}
	var out_path: Array[int] = []
	var ok := _dfs(board.current_square(), visited_mask, remaining_needed, out_path, ctx)
	return {
		"solvable": ok,
		"remaining_path": out_path if ok else [],
		"explored": int(ctx.explored),
	}


static func _dfs(
	cur: int,
	visited_mask: int,
	rem: int,
	out_path: Array[int],
	ctx: Dictionary
) -> bool:
	if rem == 0:
		return true
	ctx.explored = int(ctx.explored) + 1
	if int(ctx.explored) > int(ctx.budget):
		return false

	var adj: Array = ctx.adj
	var cur_nbrs: Array = adj[cur]

	# Score unvisited neighbors by Warnsdorff degree (fewest unvisited onward moves)
	var candidates: Array[Vector2i] = [] # (degree, sq)
	for nsq in cur_nbrs:
		if ((visited_mask >> nsq) & 1) != 0:
			continue
		var deg: int = 0
		for nn in adj[nsq]:
			if ((visited_mask >> nn) & 1) == 0:
				deg += 1
		# If rem > 1 and a neighbor has deg == 0, it would strand us unless it IS the last tile!
		if deg == 0 and rem > 1:
			continue
		candidates.append(Vector2i(deg, nsq))

	if candidates.is_empty():
		return false

	candidates.sort_custom(func(a: Vector2i, b: Vector2i): return a.x < b.x)

	for cand in candidates:
		var nxt: int = cand.y
		out_path.append(nxt)
		if _dfs(nxt, visited_mask | (1 << nxt), rem - 1, out_path, ctx):
			return true
		out_path.pop_back()
		if int(ctx.explored) > int(ctx.budget):
			return false

	return false


static func get_hint(board: KnightsTourBoard) -> Dictionary:
	if board == null or board.is_solved():
		return {}
	var res := solve_from_state(board, 25000)
	if bool(res.get("solvable", false)):
		var rem: Array = res.get("remaining_path", [])
		if not rem.is_empty():
			var preview: Array[int] = []
			for i in range(mini(3, rem.size())):
				preview.append(int(rem[i]))
			return { "dead_branch": false, "next_sq": int(rem[0]), "preview": preview }
	return { "dead_branch": true, "next_sq": -1, "preview": [] }
