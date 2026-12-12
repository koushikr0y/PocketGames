@warning_ignore("integer_division")
class_name MorphChainBoard
extends RefCounted

## Pure state & rules engine for Morph Chain:
## Your active White piece moves exclusively by capturing enemy Black pieces,
## immediately morphing into the captured piece's type until the board is cleared.

var width: int = 5
var height: int = 5
var valid_mask: int = 0
var active_sq: int = -1
var active_type: int = ChessConstants.TYPE_KNIGHT
var enemies: Dictionary = {} # int sq -> int piece_type (1..6)
var move_history: Array[Dictionary] = []


func _init(p_w: int = 5, p_h: int = 5) -> void:
	width = clampi(p_w, 3, 6)
	height = clampi(p_h, 3, 6)
	valid_mask = (1 << (width * height)) - 1


func total_squares() -> int:
	return width * height


func is_tile_valid(sq: int) -> bool:
	return sq >= 0 and sq < width * height and ((valid_mask & (1 << sq)) != 0)


func clone() -> MorphChainBoard:
	var copy := MorphChainBoard.new(width, height)
	copy.valid_mask = valid_mask
	copy.active_sq = active_sq
	copy.active_type = active_type
	copy.enemies = enemies.duplicate()
	copy.move_history = move_history.duplicate(true)
	return copy


func get_legal_captures() -> Array[int]:
	var targets: Array[int] = []
	if active_sq < 0 or not is_tile_valid(active_sq):
		return targets

	var sx: int = active_sq % width
	var sy: int = active_sq / width

	match active_type:
		ChessConstants.TYPE_PAWN:
			for d in [Vector2i(-1, -1), Vector2i(1, -1)]:
				var nx: int = sx + d.x
				var ny: int = sy + d.y
				if nx >= 0 and nx < width and ny >= 0 and ny < height:
					var nsq: int = ny * width + nx
					if is_tile_valid(nsq) and enemies.has(nsq):
						targets.append(nsq)
		ChessConstants.TYPE_KNIGHT:
			for d in ChessConstants.KNIGHT_DIRS:
				var nx: int = sx + d.x
				var ny: int = sy + d.y
				if nx >= 0 and nx < width and ny >= 0 and ny < height:
					var nsq: int = ny * width + nx
					if is_tile_valid(nsq) and enemies.has(nsq):
						targets.append(nsq)
		ChessConstants.TYPE_KING:
			for d in ChessConstants.QUEEN_DIRS:
				var nx: int = sx + d.x
				var ny: int = sy + d.y
				if nx >= 0 and nx < width and ny >= 0 and ny < height:
					var nsq: int = ny * width + nx
					if is_tile_valid(nsq) and enemies.has(nsq):
						targets.append(nsq)
		ChessConstants.TYPE_ROOK, ChessConstants.TYPE_BISHOP, ChessConstants.TYPE_QUEEN:
			var dirs: Array[Vector2i] = ChessConstants.ROOK_DIRS
			if active_type == ChessConstants.TYPE_BISHOP:
				dirs = ChessConstants.BISHOP_DIRS
			elif active_type == ChessConstants.TYPE_QUEEN:
				dirs = ChessConstants.QUEEN_DIRS
			for d in dirs:
				var nx: int = sx + d.x
				var ny: int = sy + d.y
				while nx >= 0 and nx < width and ny >= 0 and ny < height:
					var nsq: int = ny * width + nx
					if not is_tile_valid(nsq):
						break
					if enemies.has(nsq):
						targets.append(nsq)
						break
					nx += d.x
					ny += d.y
	return targets


func apply_capture(to_sq: int) -> Dictionary:
	var legal := get_legal_captures()
	if not legal.has(to_sq):
		return {}
	var cap_type: int = int(enemies[to_sq])
	var rec := {
		"prev_sq": active_sq,
		"prev_type": active_type,
		"captured_sq": to_sq,
		"captured_type": cap_type,
	}
	move_history.append(rec)
	enemies.erase(to_sq)
	active_sq = to_sq
	active_type = cap_type
	return rec


func undo() -> bool:
	if move_history.is_empty():
		return false
	var rec: Dictionary = move_history.pop_back()
	enemies[int(rec["captured_sq"])] = int(rec["captured_type"])
	active_sq = int(rec["prev_sq"])
	active_type = int(rec["prev_type"])
	return true


func is_solved() -> bool:
	return enemies.is_empty()


func is_dead_end() -> bool:
	return (not enemies.is_empty()) and get_legal_captures().is_empty()


func targets_remaining() -> int:
	return enemies.size()


func serialize() -> Dictionary:
	var e_arr: Array = []
	for sq in enemies.keys():
		e_arr.append([int(sq), int(enemies[sq])])
	return {
		"width": width,
		"height": height,
		"valid_mask": valid_mask,
		"active_sq": active_sq,
		"active_type": active_type,
		"enemies": e_arr,
	}


static func deserialize(d: Dictionary) -> MorphChainBoard:
	var b := MorphChainBoard.new(int(d.get("width", 5)), int(d.get("height", 5)))
	b.valid_mask = int(d.get("valid_mask", b.valid_mask))
	b.active_sq = int(d.get("active_sq", 0))
	b.active_type = int(d.get("active_type", ChessConstants.TYPE_KNIGHT))
	b.enemies.clear()
	var e_raw: Variant = d.get("enemies", [])
	if e_raw is Array:
		for item in e_raw:
			if item is Array and item.size() >= 2:
				b.enemies[int(item[0])] = int(item[1])
	return b


static func piece_type_name(ptype: int) -> String:
	match ptype:
		ChessConstants.TYPE_PAWN:
			return "Pawn"
		ChessConstants.TYPE_KNIGHT:
			return "Knight"
		ChessConstants.TYPE_BISHOP:
			return "Bishop"
		ChessConstants.TYPE_ROOK:
			return "Rook"
		ChessConstants.TYPE_QUEEN:
			return "Queen"
		ChessConstants.TYPE_KING:
			return "King"
	return "Piece"
