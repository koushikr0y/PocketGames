@warning_ignore("integer_division")
class_name ChessState
extends RefCounted

## Compact chess position supporting 4x4 to 6x6 boards, irregular cutout masks,
## optional White King (Pocket Chess style), and fast in-place make/unmake for search.

var width: int = 5
var height: int = 5
var valid_mask: int = 0
var board: PackedByteArray = PackedByteArray()
var white_king_sq: int = -1
var black_king_sq: int = -1
var turn: int = ChessConstants.WHITE
var zobrist_hash: int = 0


func _init(w: int = 5, h: int = 5, mask: int = -1) -> void:
	ChessConstants.ensure_zobrist()
	width = clampi(w, 4, 6)
	height = clampi(h, 4, 6)
	var total: int = width * height
	if mask < 0:
		valid_mask = (1 << total) - 1
	else:
		valid_mask = mask & ((1 << total) - 1)
	board.resize(total)
	board.fill(ChessConstants.EMPTY)
	recompute_metadata()


func clone() -> ChessState:
	var copy := ChessState.new(width, height, valid_mask)
	copy.board = board.duplicate()
	copy.white_king_sq = white_king_sq
	copy.black_king_sq = black_king_sq
	copy.turn = turn
	copy.zobrist_hash = zobrist_hash
	return copy


func sq_index(x: int, y: int) -> int:
	return y * width + x


func sq_x(sq: int) -> int:
	return sq % width


func sq_y(sq: int) -> int:
	return sq / width


func is_xy_valid(x: int, y: int) -> bool:
	if x < 0 or x >= width or y < 0 or y >= height:
		return false
	return ((valid_mask >> (y * width + x)) & 1) == 1


func is_sq_valid(sq: int) -> bool:
	if sq < 0 or sq >= width * height:
		return false
	return ((valid_mask >> sq) & 1) == 1


func set_piece_xy(x: int, y: int, piece: int) -> void:
	if not is_xy_valid(x, y):
		return
	set_piece(y * width + x, piece)


func set_piece(sq: int, piece: int) -> void:
	var old_p: int = board[sq]
	if old_p == piece:
		return
	if old_p != ChessConstants.EMPTY:
		zobrist_hash ^= ChessConstants.zobrist_pieces[sq][old_p]
		if old_p == ChessConstants.W_KING:
			white_king_sq = -1
		elif old_p == ChessConstants.B_KING:
			black_king_sq = -1
	board[sq] = piece
	if piece != ChessConstants.EMPTY:
		zobrist_hash ^= ChessConstants.zobrist_pieces[sq][piece]
		if piece == ChessConstants.W_KING:
			white_king_sq = sq
		elif piece == ChessConstants.B_KING:
			black_king_sq = sq


func recompute_metadata() -> void:
	ChessConstants.ensure_zobrist()
	white_king_sq = -1
	black_king_sq = -1
	zobrist_hash = valid_mask * 0x9E3779B9
	for sq in range(width * height):
		var p: int = board[sq]
		if p != ChessConstants.EMPTY:
			zobrist_hash ^= ChessConstants.zobrist_pieces[sq][p]
			if p == ChessConstants.W_KING:
				white_king_sq = sq
			elif p == ChessConstants.B_KING:
				black_king_sq = sq
	if turn == ChessConstants.BLACK:
		zobrist_hash ^= ChessConstants.zobrist_turn


func is_square_attacked(sq: int, by_color: int) -> bool:
	var x: int = sq % width
	var y: int = sq / width

	# Pawns
	var enemy_pawn: int = ChessConstants.make_piece(by_color, ChessConstants.TYPE_PAWN)
	var pawn_src_y: int = y + 1 if by_color == ChessConstants.WHITE else y - 1
	if is_xy_valid(x - 1, pawn_src_y) and board[pawn_src_y * width + (x - 1)] == enemy_pawn:
		return true
	if is_xy_valid(x + 1, pawn_src_y) and board[pawn_src_y * width + (x + 1)] == enemy_pawn:
		return true

	# Knights
	var enemy_knight: int = ChessConstants.make_piece(by_color, ChessConstants.TYPE_KNIGHT)
	for d in ChessConstants.KNIGHT_DIRS:
		var nx: int = x + d.x
		var ny: int = y + d.y
		if is_xy_valid(nx, ny) and board[ny * width + nx] == enemy_knight:
			return true

	# King (distance 1)
	var enemy_king: int = ChessConstants.make_piece(by_color, ChessConstants.TYPE_KING)
	for d in ChessConstants.QUEEN_DIRS:
		var nx: int = x + d.x
		var ny: int = y + d.y
		if is_xy_valid(nx, ny) and board[ny * width + nx] == enemy_king:
			return true

	# Orthogonal sliders (Rook / Queen)
	var enemy_rook: int = ChessConstants.make_piece(by_color, ChessConstants.TYPE_ROOK)
	var enemy_queen: int = ChessConstants.make_piece(by_color, ChessConstants.TYPE_QUEEN)
	for d in ChessConstants.ROOK_DIRS:
		var nx: int = x + d.x
		var ny: int = y + d.y
		while is_xy_valid(nx, ny):
			var p: int = board[ny * width + nx]
			if p != ChessConstants.EMPTY:
				if p == enemy_rook or p == enemy_queen:
					return true
				break
			nx += d.x
			ny += d.y

	# Diagonal sliders (Bishop / Queen)
	var enemy_bishop: int = ChessConstants.make_piece(by_color, ChessConstants.TYPE_BISHOP)
	for d in ChessConstants.BISHOP_DIRS:
		var nx: int = x + d.x
		var ny: int = y + d.y
		while is_xy_valid(nx, ny):
			var p: int = board[ny * width + nx]
			if p != ChessConstants.EMPTY:
				if p == enemy_bishop or p == enemy_queen:
					return true
				break
			nx += d.x
			ny += d.y

	return false


func is_in_check(color: int) -> bool:
	var ksq: int = white_king_sq if color == ChessConstants.WHITE else black_king_sq
	if ksq == -1:
		return false
	return is_square_attacked(ksq, 1 - color)


func apply_move(m: int) -> int:
	var from_sq: int = m & 63
	var to_sq: int = (m >> 6) & 63
	var promo: int = (m >> 12) & 7

	var moving_piece: int = board[from_sq]
	var captured: int = board[to_sq]
	var undo_info: int = (captured & 15) | ((white_king_sq + 1) << 4) | ((black_king_sq + 1) << 10)

	# Clear from_sq
	zobrist_hash ^= ChessConstants.zobrist_pieces[from_sq][moving_piece]
	board[from_sq] = ChessConstants.EMPTY

	# Remove captured piece if any
	if captured != ChessConstants.EMPTY:
		zobrist_hash ^= ChessConstants.zobrist_pieces[to_sq][captured]
		if captured == ChessConstants.W_KING:
			white_king_sq = -1
		elif captured == ChessConstants.B_KING:
			black_king_sq = -1

	# Place moving (or promoted) piece
	var final_piece: int = moving_piece
	if promo != ChessConstants.TYPE_NONE:
		final_piece = ChessConstants.make_piece(ChessConstants.piece_color(moving_piece), promo)
	board[to_sq] = final_piece
	zobrist_hash ^= ChessConstants.zobrist_pieces[to_sq][final_piece]

	if final_piece == ChessConstants.W_KING:
		white_king_sq = to_sq
	elif final_piece == ChessConstants.B_KING:
		black_king_sq = to_sq

	turn = 1 - turn
	zobrist_hash ^= ChessConstants.zobrist_turn
	return undo_info


func undo_move(m: int, undo_info: int) -> void:
	var from_sq: int = m & 63
	var to_sq: int = (m >> 6) & 63
	var promo: int = (m >> 12) & 7

	turn = 1 - turn
	zobrist_hash ^= ChessConstants.zobrist_turn

	var placed_piece: int = board[to_sq]
	zobrist_hash ^= ChessConstants.zobrist_pieces[to_sq][placed_piece]

	var original_piece: int = placed_piece
	if promo != ChessConstants.TYPE_NONE:
		original_piece = ChessConstants.make_piece(turn, ChessConstants.TYPE_PAWN)

	board[from_sq] = original_piece
	zobrist_hash ^= ChessConstants.zobrist_pieces[from_sq][original_piece]

	var captured: int = undo_info & 15
	board[to_sq] = captured
	if captured != ChessConstants.EMPTY:
		zobrist_hash ^= ChessConstants.zobrist_pieces[to_sq][captured]

	white_king_sq = ((undo_info >> 4) & 63) - 1
	black_king_sq = ((undo_info >> 10) & 63) - 1


func generate_pseudo_legal_moves() -> PackedInt32Array:
	var moves := PackedInt32Array()
	var total: int = width * height
	var us: int = turn
	var promo_rank: int = 0 if us == ChessConstants.WHITE else (height - 1)
	var pawn_dir: int = -1 if us == ChessConstants.WHITE else 1

	for sq in range(total):
		var p: int = board[sq]
		if p == ChessConstants.EMPTY or ChessConstants.piece_color(p) != us:
			continue
		var ptype: int = p & 7
		var x: int = sq % width
		var y: int = sq / width

		match ptype:
			ChessConstants.TYPE_PAWN:
				var ny: int = y + pawn_dir
				# Forward 1
				if is_xy_valid(x, ny):
					var fsq: int = ny * width + x
					if board[fsq] == ChessConstants.EMPTY:
						if ny == promo_rank:
							moves.append(ChessConstants.pack_move(sq, fsq, ChessConstants.TYPE_QUEEN))
							moves.append(ChessConstants.pack_move(sq, fsq, ChessConstants.TYPE_ROOK))
							moves.append(ChessConstants.pack_move(sq, fsq, ChessConstants.TYPE_BISHOP))
							moves.append(ChessConstants.pack_move(sq, fsq, ChessConstants.TYPE_KNIGHT))
						else:
							moves.append(ChessConstants.pack_move(sq, fsq))
				# Captures
				for dx in [-1, 1]:
					var cx: int = x + dx
					if is_xy_valid(cx, ny):
						var csq: int = ny * width + cx
						var target: int = board[csq]
						if target != ChessConstants.EMPTY and ChessConstants.piece_color(target) != us:
							if ny == promo_rank:
								moves.append(ChessConstants.pack_move(sq, csq, ChessConstants.TYPE_QUEEN))
								moves.append(ChessConstants.pack_move(sq, csq, ChessConstants.TYPE_ROOK))
								moves.append(ChessConstants.pack_move(sq, csq, ChessConstants.TYPE_BISHOP))
								moves.append(ChessConstants.pack_move(sq, csq, ChessConstants.TYPE_KNIGHT))
							else:
								moves.append(ChessConstants.pack_move(sq, csq))

			ChessConstants.TYPE_KNIGHT:
				for d in ChessConstants.KNIGHT_DIRS:
					var nx: int = x + d.x
					var ny: int = y + d.y
					if is_xy_valid(nx, ny):
						var tsq: int = ny * width + nx
						var target: int = board[tsq]
						if target == ChessConstants.EMPTY or ChessConstants.piece_color(target) != us:
							moves.append(ChessConstants.pack_move(sq, tsq))

			ChessConstants.TYPE_BISHOP:
				_add_sliding_moves(sq, x, y, us, ChessConstants.BISHOP_DIRS, moves)

			ChessConstants.TYPE_ROOK:
				_add_sliding_moves(sq, x, y, us, ChessConstants.ROOK_DIRS, moves)

			ChessConstants.TYPE_QUEEN:
				_add_sliding_moves(sq, x, y, us, ChessConstants.QUEEN_DIRS, moves)

			ChessConstants.TYPE_KING:
				for d in ChessConstants.QUEEN_DIRS:
					var nx: int = x + d.x
					var ny: int = y + d.y
					if is_xy_valid(nx, ny):
						var tsq: int = ny * width + nx
						var target: int = board[tsq]
						if target == ChessConstants.EMPTY or ChessConstants.piece_color(target) != us:
							moves.append(ChessConstants.pack_move(sq, tsq))

	return moves


func _add_sliding_moves(sq: int, x: int, y: int, us: int, dirs: Array[Vector2i], moves: PackedInt32Array) -> void:
	for d in dirs:
		var nx: int = x + d.x
		var ny: int = y + d.y
		while is_xy_valid(nx, ny):
			var tsq: int = ny * width + nx
			var target: int = board[tsq]
			if target == ChessConstants.EMPTY:
				moves.append(ChessConstants.pack_move(sq, tsq))
			else:
				if ChessConstants.piece_color(target) != us:
					moves.append(ChessConstants.pack_move(sq, tsq))
				break
			nx += d.x
			ny += d.y


func generate_legal_moves() -> PackedInt32Array:
	var pseudo: PackedInt32Array = generate_pseudo_legal_moves()
	var legal := PackedInt32Array()
	var us: int = turn
	for m in pseudo:
		var to_sq: int = (m >> 6) & 63
		# Never allow capturing enemy King directly in standard legal play
		var cap: int = board[to_sq]
		if (cap & 7) == ChessConstants.TYPE_KING:
			continue
		var undo: int = apply_move(m)
		var in_chk: bool = is_in_check(us)
		undo_move(m, undo)
		if not in_chk:
			legal.append(m)
	return legal


func is_checkmate() -> bool:
	if not is_in_check(turn):
		return false
	return generate_legal_moves().is_empty()


func is_stalemate() -> bool:
	if is_in_check(turn):
		return false
	return generate_legal_moves().is_empty()


func serialize() -> Dictionary:
	var pieces_list: Array = []
	for sq in range(width * height):
		if board[sq] != ChessConstants.EMPTY:
			pieces_list.append([sq, int(board[sq])])
	return {
		"w": width,
		"h": height,
		"mask": valid_mask,
		"turn": turn,
		"pieces": pieces_list,
	}


static func deserialize(data: Dictionary) -> ChessState:
	var st := ChessState.new(int(data.get("w", 5)), int(data.get("h", 5)), int(data.get("mask", -1)))
	st.turn = int(data.get("turn", ChessConstants.WHITE))
	for item in data.get("pieces", []):
		if item is Array and item.size() >= 2:
			st.board[int(item[0])] = int(item[1])
	st.recompute_metadata()
	return st
