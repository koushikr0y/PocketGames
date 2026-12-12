@warning_ignore("integer_division")
class_name MorphChainSolver
extends RefCounted

## Exact bounded DFS solver for Morph Chain with memoization over
## (active_sq, active_type, remaining_enemy_mask). Used by the generator and Hint system.


static func solve_from_state(board: MorphChainBoard, max_nodes: int = 18000) -> Dictionary:
	if board == null or board.is_solved():
		return {"solvable": true, "path": [], "solution_count_capped": 1}

	var work := board.clone()
	var visited_dead := {}
	var stats := {"nodes": 0, "max_nodes": max_nodes, "solutions": 0}
	var out_path: Array[int] = []
	var ok := _dfs(work, visited_dead, out_path, stats)
	return {
		"solvable": ok,
		"path": out_path,
		"nodes": stats["nodes"],
	}


static func count_solutions_bounded(board: MorphChainBoard, cap: int = 3, max_nodes: int = 6000) -> int:
	if board == null or board.is_solved():
		return 1
	var work := board.clone()
	var stats := {"nodes": 0, "max_nodes": max_nodes, "found": 0, "cap": cap}
	_dfs_count(work, stats)
	return int(stats["found"])


static func _dfs(
	board: MorphChainBoard,
	visited_dead: Dictionary,
	out_path: Array[int],
	stats: Dictionary
) -> bool:
	if board.is_solved():
		return true
	stats["nodes"] = int(stats["nodes"]) + 1
	if int(stats["nodes"]) > int(stats["max_nodes"]):
		return false

	var mask: int = _enemies_mask(board)
	var state_key := "%d:%d:%d" % [board.active_sq, board.active_type, mask]
	if visited_dead.has(state_key):
		return false

	var legals := board.get_legal_captures()
	for target_sq in legals:
		board.apply_capture(target_sq)
		out_path.append(target_sq)
		if _dfs(board, visited_dead, out_path, stats):
			board.undo()
			return true
		out_path.pop_back()
		board.undo()

	visited_dead[state_key] = true
	return false


static func _dfs_count(board: MorphChainBoard, stats: Dictionary) -> void:
	if int(stats["found"]) >= int(stats["cap"]):
		return
	if board.is_solved():
		stats["found"] = int(stats["found"]) + 1
		return
	stats["nodes"] = int(stats["nodes"]) + 1
	if int(stats["nodes"]) > int(stats["max_nodes"]):
		return

	var legals := board.get_legal_captures()
	for target_sq in legals:
		board.apply_capture(target_sq)
		_dfs_count(board, stats)
		board.undo()
		if int(stats["found"]) >= int(stats["cap"]):
			return


static func _enemies_mask(board: MorphChainBoard) -> int:
	var m: int = 0
	for sq in board.enemies.keys():
		m |= (1 << int(sq))
	return m
