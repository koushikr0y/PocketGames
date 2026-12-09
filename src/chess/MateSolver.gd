@warning_ignore("integer_division")
class_name MateSolver
extends RefCounted

## Exact Mate-in-N solver and live opponent defense / hint engine.
## Uses iterative deepening by move depth (1..N) + AND/OR Zobrist transposition cache.

const DEFAULT_MAX_NODES: int = 250000

var _proven_plies: Dictionary = {}
var _disproven_plies: Dictionary = {}
var _nodes: int = 0
var _max_nodes: int = DEFAULT_MAX_NODES
var aborted: bool = false


func clear_cache() -> void:
	_proven_plies.clear()
	_disproven_plies.clear()


## Returns { "found": bool, "mate_in_moves": int, "best_move": int, "aborted": bool }
## Searches shortest forced mate from 1 up to max_moves (when state.turn == WHITE).
func find_mate(state: ChessState, max_moves: int, max_nodes: int = DEFAULT_MAX_NODES) -> Dictionary:
	clear_cache()
	_nodes = 0
	_max_nodes = max_nodes
	aborted = false

	for m_depth in range(1, max_moves + 1):
		var plies: int = m_depth * 2 - 1
		var res: Dictionary = _search_root(state, plies)
		if aborted:
			return { "found": false, "mate_in_moves": 0, "best_move": 0, "aborted": true }
		if res.found:
			return { "found": true, "mate_in_moves": m_depth, "best_move": res.best_move, "aborted": false }

	return { "found": false, "mate_in_moves": 0, "best_move": 0, "aborted": false }


## Returns true iff White has a forced mate in `target_n` moves AND NO forced mate in `<= target_n - 1` moves.
func is_exact_mate_in(state: ChessState, target_n: int, max_nodes: int = 120000) -> Dictionary:
	var res := find_mate(state, target_n, max_nodes)
	if res.aborted:
		return { "exact": false, "aborted": true, "best_move": 0, "first_move_count": 0 }
	if not res.found or res.mate_in_moves != target_n:
		return { "exact": false, "aborted": false, "best_move": 0, "first_move_count": 0 }

	# Count how many distinct first moves force mate in target_n (useful to prefer cleaner puzzles)
	var winning_first_moves: int = 0
	var moves := state.generate_legal_moves()
	var rem_plies: int = (target_n - 1) * 2
	for m in moves:
		var undo := state.apply_move(m)
		var ok: bool = false
		if rem_plies == 0:
			ok = state.is_checkmate()
		else:
			ok = _can_force_mate(state, rem_plies)
		state.undo_move(m, undo)
		if aborted:
			return { "exact": false, "aborted": true, "best_move": res.best_move, "first_move_count": 0 }
		if ok:
			winning_first_moves += 1

	return {
		"exact": true,
		"aborted": false,
		"best_move": res.best_move,
		"first_move_count": winning_first_moves
	}


## Picks the best defensive move for Black when White has `attacker_moves_left` moves remaining.
## If White blundered and mate is avoidable, Black chooses the strongest refutation;
## otherwise Black delays checkmate for as many moves as possible.
func pick_opponent_response(state: ChessState, attacker_moves_left: int) -> int:
	var legal: PackedInt32Array = state.generate_legal_moves()
	if legal.is_empty():
		return 0

	var best_move: int = legal[0]
	var best_score: int = -9999999

	for m in legal:
		var undo := state.apply_move(m)
		var res := find_mate(state, attacker_moves_left, 200000)
		var mat_score: int = _material_balance_black(state)
		var mob_score: int = state.generate_legal_moves().size()
		var white_mated: bool = (mob_score == 0 and state.is_in_check(ChessConstants.WHITE))
		var white_stale: bool = (mob_score == 0 and not white_mated)
		state.undo_move(m, undo)

		var score: int = 0
		if not res.found:
			# Refuted forced mate! Strongly prefer mating/stalemating White or winning material.
			score = 1000000 + (500000 if white_mated else (200000 if white_stale else 0)) + mat_score * 10 + mob_score
		else:
			# Still losing, so delay mate as long as possible.
			score = res.mate_in_moves * 10000 + mat_score * 5 + mob_score

		if score > best_score:
			best_score = score
			best_move = m

	return best_move


func get_hint_move(state: ChessState, attacker_moves_left: int) -> int:
	var res := find_mate(state, attacker_moves_left, 400000)
	if res.found:
		return res.best_move
	return 0


func _search_root(state: ChessState, plies: int) -> Dictionary:
	var moves := _ordered_moves(state, plies)
	for m in moves:
		var undo := state.apply_move(m)
		var ok: bool
		if plies == 1:
			ok = state.is_checkmate()
		else:
			ok = _can_force_mate(state, plies - 1)
		state.undo_move(m, undo)
		if aborted:
			return { "found": false, "best_move": 0 }
		if ok:
			return { "found": true, "best_move": m }
	return { "found": false, "best_move": 0 }


func _can_force_mate(state: ChessState, plies_left: int) -> bool:
	_nodes += 1
	if _nodes > _max_nodes:
		aborted = true
		return false

	var h: int = state.zobrist_hash
	if _proven_plies.has(h) and plies_left >= int(_proven_plies[h]):
		return true
	if _disproven_plies.has(h) and plies_left <= int(_disproven_plies[h]):
		return false

	if state.turn == ChessConstants.BLACK:
		var moves := _ordered_moves(state, plies_left)
		if moves.is_empty():
			var mated: bool = state.is_in_check(ChessConstants.BLACK)
			if mated:
				_proven_plies[h] = 0
			else:
				_disproven_plies[h] = 99
			return mated

		if plies_left <= 0:
			_disproven_plies[h] = 0
			return false

		for m in moves:
			var undo := state.apply_move(m)
			var forced := _can_force_mate(state, plies_left - 1)
			state.undo_move(m, undo)
			if aborted:
				return false
			if not forced:
				_record_disproven(h, plies_left)
				return false

		_record_proven(h, plies_left)
		return true
	else:
		if plies_left <= 0:
			_disproven_plies[h] = 0
			return false

		var moves := _ordered_moves(state, plies_left)
		if moves.is_empty():
			_disproven_plies[h] = 99
			return false

		for m in moves:
			var undo := state.apply_move(m)
			var ok: bool
			if plies_left == 1:
				ok = state.is_checkmate()
			else:
				ok = _can_force_mate(state, plies_left - 1)
			state.undo_move(m, undo)
			if aborted:
				return false
			if ok:
				_record_proven(h, plies_left)
				return true

		_record_disproven(h, plies_left)
		return false


func _record_proven(h: int, plies: int) -> void:
	if not _proven_plies.has(h) or plies < int(_proven_plies[h]):
		_proven_plies[h] = plies


func _record_disproven(h: int, plies: int) -> void:
	if not _disproven_plies.has(h) or plies > int(_disproven_plies[h]):
		_disproven_plies[h] = plies


func _ordered_moves(state: ChessState, plies_left: int) -> PackedInt32Array:
	var raw: PackedInt32Array = state.generate_legal_moves()
	if raw.size() <= 1:
		return raw

	var is_white: bool = (state.turn == ChessConstants.WHITE)
	var bkx: int = state.black_king_sq % state.width if state.black_king_sq >= 0 else 0
	var bky: int = state.black_king_sq / state.width if state.black_king_sq >= 0 else 0

	var scored: Array = []
	for m in raw:
		var from_sq: int = m & 63
		var to_sq: int = (m >> 6) & 63
		var promo: int = (m >> 12) & 7
		var cap: int = state.board[to_sq]

		var undo := state.apply_move(m)
		var gives_check: bool = state.is_in_check(state.turn)
		state.undo_move(m, undo)

		# On final White ply (plies_left == 1), only checking moves can possibly checkmate!
		if is_white and plies_left == 1 and not gives_check:
			continue

		var s: int = 0
		if is_white:
			if gives_check:
				s += 50000
			if promo != ChessConstants.TYPE_NONE:
				s += 10000 + promo * 100
			if cap != ChessConstants.EMPTY:
				s += 4000 + ChessConstants.piece_value(cap) - (ChessConstants.piece_value(state.board[from_sq]) / 10)
			# Prefer moves moving closer to Black King
			var tx: int = to_sq % state.width
			var ty: int = to_sq / state.width
			var dist: int = maxi(absi(tx - bkx), absi(ty - bky))
			s += (8 - dist) * 20
		else:
			# Defender wants captures & checks & King escapes first to refute quickly
			if cap != ChessConstants.EMPTY:
				s += 20000 + ChessConstants.piece_value(cap)
			if gives_check:
				s += 15000
			if (state.board[from_sq] & 7) == ChessConstants.TYPE_KING:
				s += 5000

		scored.append((s << 16) | (m & 0xFFFF))

	scored.sort()
	var ordered := PackedInt32Array()
	ordered.resize(scored.size())
	var idx: int = 0
	for i in range(scored.size() - 1, -1, -1):
		ordered[idx] = int(scored[i]) & 0xFFFF
		idx += 1
	return ordered


func _material_balance_black(state: ChessState) -> int:
	var score: int = 0
	for sq in range(state.width * state.height):
		var p: int = state.board[sq]
		if p == ChessConstants.EMPTY:
			continue
		var v: int = ChessConstants.piece_value(p)
		if ChessConstants.piece_color(p) == ChessConstants.BLACK:
			score += v
		else:
			score -= v
	return score
