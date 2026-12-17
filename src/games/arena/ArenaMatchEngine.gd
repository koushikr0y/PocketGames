@warning_ignore("integer_division")
class_name ArenaMatchEngine
extends RefCounted

## Rating-calibrated opponent profile generator & threaded 6x6 alpha-beta search engine.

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

# Positional bonus tables for 6x6 board (indexed as y*6 + x, from White perspective)
const PST_CENTER_6X6: Array[int] = [
	0,  4,  8,  8,  4,  0,
	4, 14, 22, 22, 14,  4,
	8, 22, 34, 34, 22,  8,
	8, 22, 34, 34, 22,  8,
	4, 14, 22, 22, 14,  4,
	0,  4,  8,  8,  4,  0,
]

const PST_PAWN_WHITE_6X6: Array[int] = [
	 0,  0,  0,  0,  0,  0,
	55, 60, 65, 65, 60, 55,
	24, 30, 38, 38, 30, 24,
	 8, 12, 22, 22, 12,  8,
	 0,  2,  6,  6,  2,  0,
	 0,  0,  0,  0,  0,  0,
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
	var depth: int = 3 if (target_rating >= 1020 and time_left_sec > 18.0) else 2
	if time_left_sec < 8.0:
		depth = 2

	var scored: Array[Dictionary] = []
	var ordered := _order_moves(work, legal)
	for m in ordered:
		var u := work.apply_move(m)
		var val: int = -_negamax(work, depth - 1, -999999, 999999)
		work.undo_move(m, u)
		scored.append({"move": m, "score": val})

	scored.sort_custom(func(a, b): return int(a["score"]) > int(b["score"]))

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


static func _negamax(state: ChessState, depth: int, alpha: int, beta: int) -> int:
	var legal := state.generate_legal_moves()
	if legal.is_empty():
		if state.is_in_check(state.turn):
			return -50000 - depth * 10
		return 0
	if depth <= 0:
		return _quiescence(state, alpha, beta, 2)

	var best: int = -999999
	var ordered := _order_moves(state, legal)
	for m in ordered:
		var u := state.apply_move(m)
		var val: int = -_negamax(state, depth - 1, -beta, -alpha)
		state.undo_move(m, u)
		if val > best:
			best = val
		if val > alpha:
			alpha = val
		if alpha >= beta:
			break
	return best


static func _quiescence(state: ChessState, alpha: int, beta: int, qdepth: int) -> int:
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
		var score: int = -_quiescence(state, -beta, -alpha, qdepth - 1)
		state.undo_move(m, u)
		if score >= beta:
			return beta
		if score > alpha:
			alpha = score
	return alpha


static func evaluate_static(state: ChessState) -> int:
	## Static material + 6x6 positional evaluation relative to state.turn.
	var score_white: int = 0
	var total: int = state.width * state.height
	for sq in range(total):
		var p: int = state.board[sq]
		if p == ChessConstants.EMPTY:
			continue
		var col := ChessConstants.piece_color(p)
		var ptype := p & 7
		var val: int = ChessConstants.PIECE_VALUES[ptype]
		var pos_sq: int = sq if col == ChessConstants.WHITE else ((state.height - 1 - (sq / state.width)) * state.width + (sq % state.width))
		if ptype == ChessConstants.TYPE_PAWN:
			val += PST_PAWN_WHITE_6X6[pos_sq]
		elif ptype != ChessConstants.TYPE_KING:
			val += PST_CENTER_6X6[pos_sq]
		if col == ChessConstants.WHITE:
			score_white += val
		else:
			score_white -= val
	return score_white if state.turn == ChessConstants.WHITE else -score_white


static func _order_moves(state: ChessState, legal: PackedInt32Array) -> Array[int]:
	var pairs: Array[Array] = []
	for m in legal:
		var to_sq := ChessConstants.move_to(m)
		var cap := state.board[to_sq]
		var promo := ChessConstants.move_promo(m)
		var key: int = 0
		if cap != ChessConstants.EMPTY:
			var mover := state.board[ChessConstants.move_from(m)]
			key += 10000 + ChessConstants.piece_value(cap) * 10 - ChessConstants.piece_value(mover)
		if promo != ChessConstants.TYPE_NONE:
			key += 9000 + ChessConstants.PIECE_VALUES[promo]
		key += PST_CENTER_6X6[to_sq]
		pairs.append([key, int(m)])
	pairs.sort_custom(func(a, b): return int(a[0]) > int(b[0]))
	var out: Array[int] = []
	for p in pairs:
		out.append(int(p[1]))
	return out
