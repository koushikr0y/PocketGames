@warning_ignore("integer_division")
class_name KnightsTourBoard
extends RefCounted

## Pure Knight's Tour cutout board state: irregular valid_mask grid, sequential
## visit path, legal L-jump queries, trail backtracking, dead-end check, and serialization.

var width: int = 5
var height: int = 5
var valid_mask: int = 0
var start_sq: int = 0
var path: Array[int] = []
var solution_path: Array[int] = []


func setup(p_w: int, p_h: int, p_mask: int, p_start: int, p_sol_path: Array[int] = []) -> void:
	width = p_w
	height = p_h
	valid_mask = p_mask
	start_sq = p_start
	path = [start_sq]
	solution_path = p_sol_path.duplicate()


func clone() -> KnightsTourBoard:
	var copy := KnightsTourBoard.new()
	copy.width = width
	copy.height = height
	copy.valid_mask = valid_mask
	copy.start_sq = start_sq
	copy.path = path.duplicate()
	copy.solution_path = solution_path.duplicate()
	return copy


func is_valid_square(sq: int) -> bool:
	if sq < 0 or sq >= width * height:
		return false
	return ((valid_mask >> sq) & 1) != 0


func active_count() -> int:
	var cnt: int = 0
	for sq in range(width * height):
		if ((valid_mask >> sq) & 1) != 0:
			cnt += 1
	return cnt


func current_square() -> int:
	return path[path.size() - 1] if not path.is_empty() else start_sq


func is_visited(sq: int) -> bool:
	return path.has(sq)


func visit_order(sq: int) -> int:
	return path.find(sq)


func get_legal_next_squares() -> Array[int]:
	var cur := current_square()
	var cx: int = cur % width
	var cy: int = cur / width
	var out: Array[int] = []
	for d in ChessConstants.KNIGHT_DIRS:
		var nx: int = cx + d.x
		var ny: int = cy + d.y
		if nx >= 0 and nx < width and ny >= 0 and ny < height:
			var nsq: int = ny * width + nx
			if is_valid_square(nsq) and not path.has(nsq):
				out.append(nsq)
	return out


func step_to(sq: int) -> bool:
	if not get_legal_next_squares().has(sq):
		return false
	path.append(sq)
	return true


func undo_step() -> int:
	if path.size() <= 1:
		return -1
	path.pop_back()
	return current_square()


func rewind_to_square(sq: int) -> bool:
	var idx: int = path.find(sq)
	if idx < 0 or idx >= path.size() - 1:
		return false
	path.resize(idx + 1)
	return true


func is_solved() -> bool:
	return path.size() >= active_count() and active_count() > 0


func is_dead_end() -> bool:
	return not is_solved() and get_legal_next_squares().is_empty()


func serialize() -> Dictionary:
	return {
		"w": width,
		"h": height,
		"mask": valid_mask,
		"start": start_sq,
		"path": path.duplicate(),
		"sol": solution_path.duplicate(),
	}


static func deserialize(d: Dictionary) -> KnightsTourBoard:
	var b := KnightsTourBoard.new()
	b.width = int(d.get("w", 5))
	b.height = int(d.get("h", 5))
	b.valid_mask = int(d.get("mask", 0))
	b.start_sq = int(d.get("start", 0))
	var p_arr: Variant = d.get("path", [b.start_sq])
	if p_arr is Array:
		for v in p_arr:
			b.path.append(int(v))
	if b.path.is_empty():
		b.path = [b.start_sq]
	var s_arr: Variant = d.get("sol", [])
	if s_arr is Array:
		for v in s_arr:
			b.solution_path.append(int(v))
	return b
