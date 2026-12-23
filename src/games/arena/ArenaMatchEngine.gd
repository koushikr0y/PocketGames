@warning_ignore("integer_division")
class_name ArenaMatchEngine
extends RefCounted

## Rating-calibrated opponent profile generator & threaded 8x8 alpha-beta search engine.

const PLAYER_POOL: Array[Array] = [
	["Aarav_IN", "IN", "3b82f6"],
	["SofiaChess", "ES", "ec4899"],
	["LucasM98", "BR", "10b981"],
	["Toby_UK", "GB", "f59e0b"],
	["MinaK_JP", "JP", "8b5cf6"],
	["Mateo_ARG", "AR", "06b6d4"],
	["Nora_DE", "DE", "ef4444"],
	["VikramPlays", "IN", "6366f1"],
	["ChloeV_FR", "FR", "14b8a6"],
	["Liam_CA", "CA", "f97316"],
	["Hana_KR", "KR", "a855f7"],
	["Diego_MX", "MX", "22c55e"],
	["Elena_IT", "IT", "eab308"],
	["Noah_US", "US", "0ea5e9"],
	["Yusuf_TR", "TR", "e11d48"],
	["ZoeChess", "AU", "34d399"],
]

# Standard 8x8 Positional Piece-Square Tables (indexed y*8 + x from White perspective)
const PST_PAWN_8X8: Array[int] = [
	 0,  0,  0,  0,  0,  0,  0,  0,
	50, 50, 50, 50, 50, 50, 50, 50,
	12, 16, 22, 30, 30, 22, 16, 12,
	 5,  8, 14, 26, 26, 14,  8,  5,
	 0,  2,  6, 20, 20,  6,  2,  0,
	 4, -4, -6,  4,  4, -6, -4,  4,
	 6, 10, 10,-20,-20, 10, 10,  6,
	 0,  0,  0,  0,  0,  0,  0,  0,
]

const PST_KNIGHT_8X8: Array[int] = [
	-30,-20,-15,-15,-15,-15,-20,-30,
	-20, -4,  2,  4,  4,  2, -4,-20,
	-15,  4, 14, 18, 18, 14,  4,-15,
	-15,  6, 18, 24, 24, 18,  6,-15,
	-15,  4, 18, 24, 24, 18,  4,-15,
	-15,  6, 14, 16, 16, 14,  6,-15,
	-20, -4,  2,  4,  4,  2, -4,-20,
	-30,-20,-15,-15,-15,-15,-20,-30,
]

const PST_BISHOP_8X8: Array[int] = [
	-16,-10,-10,-10,-10,-10,-10,-16,
	-10,  4,  0,  4,  4,  0,  4,-10,
	-10, 10, 12, 14, 14, 12, 10,-10,
	-10,  4, 12, 16, 16, 12,  4,-10,
	-10,  8,  8, 16, 16,  8,  8,-10,
	-10, 12, 10, 12, 12, 10, 12,-10,
	-10,  8,  0,  0,  0,  0,  8,-10,
	-16,-10,-12,-10,-10,-12,-10,-16,
]

const PST_CENTER_8X8: Array[int] = [
	-6, -2,  2,  4,  4,  2, -2, -6,
	 2,  8, 10, 12, 12, 10,  8,  2,
	-4,  4, 10, 14, 14, 10,  4, -4,
	-4,  4, 12, 16, 16, 12,  4, -4,
	-2,  4, 12, 16, 16, 12,  4, -2,
	-4,  2,  8, 10, 10,  8,  2, -4,
	 0,  4,  6,  8,  8,  6,  4,  0,
	-6, -2,  2,  6,  6,  2, -2, -6,
]

const PST_KING_MID_8X8: Array[int] = [
	-30,-40,-40,-50,-50,-40,-40,-30,
	-30,-40,-40,-50,-50,-40,-40,-30,
	-30,-40,-40,-50,-50,-40,-40,-30,
	-30,-40,-40,-50,-50,-40,-40,-30,
	-20,-30,-30,-40,-40,-30,-30,-20,
	-10,-20,-20,-20,-20,-20,-20,-10,
	 14, 14, -2,-10,-10, -2, 14, 14,
	 18, 26, 12, -8, -4, 12, 28, 18,
]


static func generate_matched_opponent(player_rating: int, avoid_name: String = "") -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var pool := PLAYER_POOL.duplicate()
	for i in range(pool.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp: Array = pool[i]
		pool[i] = pool[j]
		pool[j] = tmp

	var pick: Array = pool[0]
	if str(pick[0]) == avoid_name and pool.size() > 1:
		pick = pool[1]

	var offset := rng.randi_range(-85, 85)
	var opp_rating := clampi(player_rating + offset, 550, 2600)
	return {
		"name": str(pick[0]),
		"region": str(pick[1]),
		"avatar_hex": str(pick[2]),
		"rating": opp_rating,
	}


static func pick_move(state: ChessState, target_rating: int, time_left_sec: float = 120.0) -> Dictionary:
	if state == null:
		return {"move": 0, "think_sec": 0.5, "score": 0}
	var legal := state.generate_legal_moves()
	if legal.is_empty():
		return {"move": 0, "think_sec": 0.4, "score": 0}
	if legal.size() == 1:
		return {"move": int(legal[0]), "think_sec": 0.65, "score": 0}

	var work := state.clone()
	var max_depth: int = 3 if (target_rating >= 1020 and time_left_sec > 20.0) else 2
	if time_left_sec < 10.0:
		max_depth = 2

	var budget := {
		"deadline_ms": Time.get_ticks_msec() + (1350 if max_depth >= 3 else 650),
		"nodes": 0,
		"aborted": false,
	}

	var ordered := _order_moves(work, legal)
	var best_completed: Array[Dictionary] = []
	for d in range(1, max_depth + 1):
		var scored: Array[Dictionary] = []
		budget["aborted"] = false
		for m in ordered:
			var u := work.apply_move(m)
			var val: int = -_negamax(work, d - 1, -999999, 999999, budget)
			work.undo_move(m, u)
			if bool(budget["aborted"]):
				break
			scored.append({"move": m, "score": val})
		if bool(budget["aborted"]) and not best_completed.is_empty():
			break
		if not scored.is_empty():
			scored.sort_custom(func(a, b): return int(a["score"]) > int(b["score"]))
			best_completed = scored
			# Reorder root moves by best scores for deeper iteration pruning
			var next_order: Array[int] = []
			for item in scored:
				next_order.append(int(item["move"]))
			ordered = next_order

	var scored: Array[Dictionary] = best_completed if not best_completed.is_empty() else [{"move": int(ordered[0]), "score": 0}]

	var chosen: Dictionary = scored[0]
	var rng := RandomNumberGenerator.new()
	rng.randomize()

	# Lower-rated opponents mix natural human inaccuracies when alternatives are close
	if target_rating < 950 and scored.size() >= 2:
		var top_score: int = int(scored[0]["score"])
		var near_pool: Array[Dictionary] = []
		for item in scored:
			if top_score - int(item["score"]) <= 70 and near_pool.size() < 3:
				near_pool.append(item)
		if near_pool.size() >= 2 and rng.randf() < 0.36:
			chosen = near_pool[rng.randi_range(0, near_pool.size() - 1)]
	elif target_rating < 1150 and scored.size() >= 2:
		if int(scored[0]["score"]) - int(scored[1]["score"]) <= 25 and rng.randf() < 0.25:
			chosen = scored[1]

	var chosen_move: int = int(chosen["move"])
	var is_capture: bool = state.board[ChessConstants.move_to(chosen_move)] != ChessConstants.EMPTY
	var think_sec: float = rng.randf_range(0.65, 1.35) if is_capture else rng.randf_range(0.95, 2.55)
	if time_left_sec < 15.0:
		think_sec = rng.randf_range(0.45, 0.95)
	think_sec = minf(think_sec, maxf(0.35, time_left_sec * 0.45))

	return {
		"move": chosen_move,
		"score": int(chosen["score"]),
		"think_sec": think_sec,
	}


static func should_accept_draw(state: ChessState, engine_color: int, move_count: int) -> bool:
	if state == null or move_count < 10:
		return false
	var eval_for_turn := evaluate_static(state)
	var eval_for_engine: int = eval_for_turn if state.turn == engine_color else -eval_for_turn
	return eval_for_engine <= 40


static func should_resign(state: ChessState, engine_color: int, move_count: int) -> bool:
	if state == null or move_count < 14:
		return false
	var eval_for_turn := evaluate_static(state)
	var eval_for_engine: int = eval_for_turn if state.turn == engine_color else -eval_for_turn
	return eval_for_engine <= -950


static func _negamax(state: ChessState, depth: int, alpha: int, beta: int, budget: Dictionary) -> int:
	budget["nodes"] = int(budget["nodes"]) + 1
	if (int(budget["nodes"]) & 255) == 0 and Time.get_ticks_msec() >= int(budget["deadline_ms"]):
		budget["aborted"] = true
		return 0

	var legal := state.generate_legal_moves()
	if legal.is_empty():
		if state.is_in_check(state.turn):
			return -50000 - depth * 10
		return 0
	if depth <= 0:
		return _quiescence(state, alpha, beta, 2, budget)

	var best: int = -999999
	var ordered := _order_moves(state, legal)
	for m in ordered:
		var u := state.apply_move(m)
		var val: int = -_negamax(state, depth - 1, -beta, -alpha, budget)
		state.undo_move(m, u)
		if bool(budget["aborted"]):
			return 0
		if val > best:
			best = val
		if val > alpha:
			alpha = val
		if alpha >= beta:
			break
	return best


static func _quiescence(state: ChessState, alpha: int, beta: int, qdepth: int, budget: Dictionary) -> int:
	budget["nodes"] = int(budget["nodes"]) + 1
	if (int(budget["nodes"]) & 255) == 0 and Time.get_ticks_msec() >= int(budget["deadline_ms"]):
		budget["aborted"] = true
		return alpha
	var stand_pat: int = evaluate_static(state)
	if qdepth <= 0:
		return stand_pat
	if stand_pat >= beta:
		return beta
	if stand_pat > alpha:
		alpha = stand_pat

	var legal := state.generate_legal_moves()
	var caps := PackedInt32Array()
	for m in legal:
		if state.board[ChessConstants.move_to(m)] != ChessConstants.EMPTY or ChessConstants.move_promo(m) != ChessConstants.TYPE_NONE:
			caps.append(m)
	if caps.is_empty():
		return alpha

	var ordered := _order_moves(state, caps)
	for m in ordered:
		var u := state.apply_move(m)
		var score: int = -_quiescence(state, -beta, -alpha, qdepth - 1, budget)
		state.undo_move(m, u)
		if bool(budget["aborted"]):
			return alpha
		if score >= beta:
			return beta
		if score > alpha:
			alpha = score
	return alpha


static func _pst_index_white(sq: int, w: int, h: int, col: int) -> int:
	var x: int = sq % w
	var y: int = sq / w
	var wy: int = y if col == ChessConstants.WHITE else (h - 1 - y)
	var sx: int = clampi((x * 8) / maxi(1, w), 0, 7) if w != 8 else x
	var sy: int = clampi((wy * 8) / maxi(1, h), 0, 7) if h != 8 else wy
	return sy * 8 + sx


static func evaluate_static(state: ChessState) -> int:
	## Static material + 8x8 positional evaluation relative to state.turn.
	var score_white: int = 0
	var total: int = state.width * state.height
	for sq in range(total):
		var p: int = state.board[sq]
		if p == ChessConstants.EMPTY:
			continue
		var col := ChessConstants.piece_color(p)
		var ptype := p & 7
		var val: int = ChessConstants.PIECE_VALUES[ptype]
		var pidx: int = _pst_index_white(sq, state.width, state.height, col)
		match ptype:
			ChessConstants.TYPE_PAWN:
				val += PST_PAWN_8X8[pidx]
			ChessConstants.TYPE_KNIGHT:
				val += PST_KNIGHT_8X8[pidx]
			ChessConstants.TYPE_BISHOP:
				val += PST_BISHOP_8X8[pidx]
			ChessConstants.TYPE_KING:
				val += PST_KING_MID_8X8[pidx]
			_:
				val += PST_CENTER_8X8[pidx]
		if col == ChessConstants.WHITE:
			score_white += val
		else:
			score_white -= val
	return score_white if state.turn == ChessConstants.WHITE else -score_white


static func _order_moves(state: ChessState, legal: PackedInt32Array) -> Array[int]:
	var pairs: Array[Array] = []
	for m in legal:
		var from_sq := ChessConstants.move_from(m)
		var to_sq := ChessConstants.move_to(m)
		var mover := state.board[from_sq]
		var cap := state.board[to_sq]
		var promo := ChessConstants.move_promo(m)
		var key: int = 0
		if cap != ChessConstants.EMPTY:
			key += 10000 + ChessConstants.piece_value(cap) * 10 - ChessConstants.piece_value(mover)
		if promo != ChessConstants.TYPE_NONE:
			key += 9000 + ChessConstants.PIECE_VALUES[promo]
		if (mover & 7) == ChessConstants.TYPE_KING and abs((to_sq % state.width) - (from_sq % state.width)) == 2:
			key += 350
		var pidx: int = _pst_index_white(to_sq, state.width, state.height, state.turn)
		key += PST_CENTER_8X8[pidx]
		pairs.append([key, int(m)])
	pairs.sort_custom(func(a, b): return int(a[0]) > int(b[0]))
	var out: Array[int] = []
	for p in pairs:
		out.append(int(p[1]))
	return out
