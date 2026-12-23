@warning_ignore("integer_division")
class_name ChessState
extends RefCounted

## Compact chess position supporting 4x4 to 8x8 boards, irregular cutout masks,
## optional White King (Pocket Chess style), optional full FIDE castling/en-passant rules,
## and fast in-place make/unmake for search.

var width: int = 5
var height: int = 5
var valid_mask: int = 0
var board: PackedByteArray = PackedByteArray()
var white_king_sq: int = -1
var black_king_sq: int = -1
var turn: int = ChessConstants.WHITE
var zobrist_hash: int = 0
var standard_rules: bool = false
var castling_rights: int = 0 # Bitmask: 1=WK, 2=WQ, 4=BK, 8=BQ
var en_passant_sq: int = -1


func _init(w: int = 5, h: int = 5, mask: int = -1, p_standard_rules: bool = false) -> void:
	ChessConstants.ensure_zobrist()
	width = clampi(w, 4, 8)
	height = clampi(h, 4, 8)
	standard_rules = p_standard_rules
	var total: int = width * height
	if mask < 0:
		valid_mask = -1 if total >= 64 else ((1 << total) - 1)
	else:
		valid_mask = mask if total >= 64 else (mask & ((1 << total) - 1))
	board.resize(total)
	board.fill(ChessConstants.EMPTY)
	recompute_metadata()


func clone() -> ChessState:
	var copy := ChessState.new(width, height, valid_mask, standard_rules)
	copy.board = board.duplicate()
	copy.white_king_sq = white_king_sq
	copy.black_king_sq = black_king_sq
	copy.turn = turn
	copy.castling_rights = castling_rights
	copy.en_passant_sq = en_passant_sq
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
	if valid_mask == -1:
		return true
	return ((valid_mask >> (y * width + x)) & 1) == 1


func is_sq_valid(sq: int) -> bool:
	if sq < 0 or sq >= width * height:
		return false
	if valid_mask == -1:
		return true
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
	if standard_rules:
		zobrist_hash ^= ChessConstants.zobrist_castling[castling_rights & 15]
		if en_passant_sq >= 0:
			zobrist_hash ^= ChessConstants.zobrist_ep_file[(en_passant_sq % width) & 7]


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
	var old_cr: int = castling_rights
	var old_ep: int = en_passant_sq
	var was_ep: int = 0

	if standard_rules:
		zobrist_hash ^= ChessConstants.zobrist_castling[old_cr & 15]
		if old_ep >= 0:
			zobrist_hash ^= ChessConstants.zobrist_ep_file[(old_ep % width) & 7]

	# Clear from_sq
	zobrist_hash ^= ChessConstants.zobrist_pieces[from_sq][moving_piece]
	board[from_sq] = ChessConstants.EMPTY

	var prev_wk: int = white_king_sq
	var prev_bk: int = black_king_sq

	# Remove captured piece if any (including En Passant)
	if captured != ChessConstants.EMPTY:
		zobrist_hash ^= ChessConstants.zobrist_pieces[to_sq][captured]
		if captured == ChessConstants.W_KING:
			white_king_sq = -1
		elif captured == ChessConstants.B_KING:
			black_king_sq = -1
	elif standard_rules and (moving_piece & 7) == ChessConstants.TYPE_PAWN and to_sq == old_ep and old_ep >= 0:
		var ep_cap_sq: int = (from_sq / width) * width + (to_sq % width)
		var ep_cap: int = board[ep_cap_sq]
		if ep_cap != ChessConstants.EMPTY:
			zobrist_hash ^= ChessConstants.zobrist_pieces[ep_cap_sq][ep_cap]
			board[ep_cap_sq] = ChessConstants.EMPTY
			was_ep = 1

	var undo_info: int = (
		(captured & 15)
		| ((prev_wk + 1) << 4)
		| ((prev_bk + 1) << 11)
		| ((old_cr & 15) << 18)
		| ((old_ep + 1) << 22)
		| (was_ep << 29)
	)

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

	if standard_rules:
		# Handle Castling rook transfer (8x8)
		if (moving_piece & 7) == ChessConstants.TYPE_KING and abs((to_sq % width) - (from_sq % width)) == 2:
			var r_from: int = -1
			var r_to: int = -1
			if to_sq == 62:
				r_from = 63; r_to = 61
			elif to_sq == 58:
				r_from = 56; r_to = 59
			elif to_sq == 6:
				r_from = 7; r_to = 5
			elif to_sq == 2:
				r_from = 0; r_to = 3
			if r_from >= 0:
				var rook_p: int = board[r_from]
				board[r_from] = ChessConstants.EMPTY
				board[r_to] = rook_p
				zobrist_hash ^= ChessConstants.zobrist_pieces[r_from][rook_p]
				zobrist_hash ^= ChessConstants.zobrist_pieces[r_to][rook_p]

		# En passant target square on double pawn push
		if (moving_piece & 7) == ChessConstants.TYPE_PAWN and abs((to_sq / width) - (from_sq / width)) == 2:
			en_passant_sq = (from_sq + to_sq) / 2
		else:
			en_passant_sq = -1

		# Update castling rights
		if from_sq == 60 or to_sq == 60:
			castling_rights &= ~3
		if from_sq == 4 or to_sq == 4:
			castling_rights &= ~12
		if from_sq == 63 or to_sq == 63:
			castling_rights &= ~1
		if from_sq == 56 or to_sq == 56:
			castling_rights &= ~2
		if from_sq == 7 or to_sq == 7:
			castling_rights &= ~4
		if from_sq == 0 or to_sq == 0:
			castling_rights &= ~8

		zobrist_hash ^= ChessConstants.zobrist_castling[castling_rights & 15]
		if en_passant_sq >= 0:
			zobrist_hash ^= ChessConstants.zobrist_ep_file[(en_passant_sq % width) & 7]

	turn = 1 - turn
	zobrist_hash ^= ChessConstants.zobrist_turn
	return undo_info


func undo_move(m: int, undo_info: int) -> void:
	var from_sq: int = m & 63
	var to_sq: int = (m >> 6) & 63
	var promo: int = (m >> 12) & 7

	if standard_rules:
		zobrist_hash ^= ChessConstants.zobrist_castling[castling_rights & 15]
		if en_passant_sq >= 0:
			zobrist_hash ^= ChessConstants.zobrist_ep_file[(en_passant_sq % width) & 7]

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

	var was_ep: int = (undo_info >> 29) & 1
	if standard_rules:
		if was_ep == 1:
			var ep_cap_sq: int = (from_sq / width) * width + (to_sq % width)
			var ep_pawn: int = ChessConstants.make_piece(1 - turn, ChessConstants.TYPE_PAWN)
			board[ep_cap_sq] = ep_pawn
			zobrist_hash ^= ChessConstants.zobrist_pieces[ep_cap_sq][ep_pawn]
		if (original_piece & 7) == ChessConstants.TYPE_KING and abs((to_sq % width) - (from_sq % width)) == 2:
			var r_from: int = -1
			var r_to: int = -1
			if to_sq == 62:
				r_from = 63; r_to = 61
			elif to_sq == 58:
				r_from = 56; r_to = 59
			elif to_sq == 6:
				r_from = 7; r_to = 5
			elif to_sq == 2:
				r_from = 0; r_to = 3
			if r_from >= 0:
				var rook_p: int = board[r_to]
				board[r_to] = ChessConstants.EMPTY
				board[r_from] = rook_p
				zobrist_hash ^= ChessConstants.zobrist_pieces[r_to][rook_p]
				zobrist_hash ^= ChessConstants.zobrist_pieces[r_from][rook_p]

		castling_rights = (undo_info >> 18) & 15
		en_passant_sq = ((undo_info >> 22) & 127) - 1
		zobrist_hash ^= ChessConstants.zobrist_castling[castling_rights & 15]
		if en_passant_sq >= 0:
			zobrist_hash ^= ChessConstants.zobrist_ep_file[(en_passant_sq % width) & 7]

	white_king_sq = ((undo_info >> 4) & 127) - 1
	black_king_sq = ((undo_info >> 11) & 127) - 1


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
							if standard_rules:
								var start_rank: int = (height - 2) if us == ChessConstants.WHITE else 1
								if y == start_rank:
									var d_ny: int = y + pawn_dir * 2
									if is_xy_valid(x, d_ny):
										var dsq: int = d_ny * width + x
										if board[dsq] == ChessConstants.EMPTY:
											moves.append(ChessConstants.pack_move(sq, dsq))
				# Captures & En Passant
				for dx in [-1, 1]:
					var cx: int = x + dx
					if is_xy_valid(cx, ny):
						var csq: int = ny * width + cx
						var target: int = board[csq]
						if (target != ChessConstants.EMPTY and ChessConstants.piece_color(target) != us) or (standard_rules and csq == en_passant_sq and en_passant_sq >= 0 and target == ChessConstants.EMPTY):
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
				if standard_rules and width == 8 and height == 8:
					if us == ChessConstants.WHITE and sq == 60 and (castling_rights & 3) != 0 and not is_square_attacked(60, ChessConstants.BLACK):
						if (castling_rights & 1) != 0 and board[61] == ChessConstants.EMPTY and board[62] == ChessConstants.EMPTY and board[63] == ChessConstants.W_ROOK and not is_square_attacked(61, ChessConstants.BLACK):
							moves.append(ChessConstants.pack_move(60, 62))
						if (castling_rights & 2) != 0 and board[59] == ChessConstants.EMPTY and board[58] == ChessConstants.EMPTY and board[57] == ChessConstants.EMPTY and board[56] == ChessConstants.W_ROOK and not is_square_attacked(59, ChessConstants.BLACK):
							moves.append(ChessConstants.pack_move(60, 58))
					elif us == ChessConstants.BLACK and sq == 4 and (castling_rights & 12) != 0 and not is_square_attacked(4, ChessConstants.WHITE):
						if (castling_rights & 4) != 0 and board[5] == ChessConstants.EMPTY and board[6] == ChessConstants.EMPTY and board[7] == ChessConstants.B_ROOK and not is_square_attacked(5, ChessConstants.WHITE):
							moves.append(ChessConstants.pack_move(4, 6))
						if (castling_rights & 8) != 0 and board[3] == ChessConstants.EMPTY and board[2] == ChessConstants.EMPTY and board[1] == ChessConstants.EMPTY and board[0] == ChessConstants.B_ROOK and not is_square_attacked(3, ChessConstants.WHITE):
							moves.append(ChessConstants.pack_move(4, 2))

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
	var out := {
		"w": width,
		"h": height,
		"mask": valid_mask,
		"turn": turn,
		"pieces": pieces_list,
	}
	if standard_rules:
		out["std"] = true
		out["cr"] = castling_rights
		out["ep"] = en_passant_sq
	return out


static func deserialize(data: Dictionary) -> ChessState:
	var is_std := bool(data.get("std", false))
	var st := ChessState.new(int(data.get("w", 5)), int(data.get("h", 5)), int(data.get("mask", -1)), is_std)
	st.turn = int(data.get("turn", ChessConstants.WHITE))
	st.castling_rights = int(data.get("cr", 0))
	st.en_passant_sq = int(data.get("ep", -1))
	for item in data.get("pieces", []):
		if item is Array and item.size() >= 2:
			st.board[int(item[0])] = int(item[1])
	st.recompute_metadata()
	return st
