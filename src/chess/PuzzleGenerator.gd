@warning_ignore("integer_division")
class_name PuzzleGenerator
extends RefCounted

## Deterministic procedural Mate-in-N puzzle generator (Levels 1..infinity).
## Combines tactical motif construction, retrograde extension, and MateSolver verification.

const MAX_ATTEMPTS_M1: int = 80
const MAX_ATTEMPTS_M2: int = 140
const MAX_ATTEMPTS_M3: int = 160
const MAX_ATTEMPTS_M4: int = 180


## Deterministic difficulty spec for any level >= 1.
static func get_level_spec(level_num: int) -> Dictionary:
	var lv: int = maxi(1, level_num)
	var target_n: int = 1
	var min_w: int = 4
	var max_w: int = 4
	var min_h: int = 4
	var max_h: int = 4
	var allow_cutout: bool = false

	if lv <= 5:
		target_n = 1
		min_w = 4; max_w = 5 if lv >= 4 else 4
		min_h = 4; max_h = 4
		allow_cutout = (lv >= 4)
	elif lv <= 30:
		target_n = 2
		min_w = 4; max_w = 5
		min_h = 4; max_h = 5
		allow_cutout = (lv >= 10)
	elif lv <= 80:
		target_n = 3
		min_w = 5; max_w = 6 if lv >= 55 else 5
		min_h = 4; max_h = 5
		allow_cutout = true
	else:
		# Endless cycling (Lv 81+)
		var phase: int = (lv - 81) % 10
		if phase == 0:
			target_n = 1 # Breather puzzle
		elif phase <= 2:
			target_n = 2
		elif phase <= 6:
			target_n = 3
		else:
			target_n = 4
		min_w = 5; max_w = 6
		min_h = 5; max_h = 6
		allow_cutout = true

	return {
		"level": lv,
		"mate_in": target_n,
		"min_w": min_w,
		"max_w": max_w,
		"min_h": min_h,
		"max_h": max_h,
		"allow_cutout": allow_cutout,
		"theme_index": (lv - 1) % ChessConstants.THEME_COLORS.size(),
	}


## Generates and verifies a deterministic puzzle for `level_num`.
## Returns { "level": int, "mate_in": int, "theme_index": int, "state": ChessState }.
static func generate_level(level_num: int) -> Dictionary:
	var spec: Dictionary = get_level_spec(level_num)
	var target_n: int = int(spec.mate_in)
	var rng := RandomNumberGenerator.new()
	rng.seed = _splitmix64(level_num * 0x6E3779B97F4A7C15 + 0x50434853)

	var solver := MateSolver.new()
	var state: ChessState = null

	match target_n:
		1:
			state = _generate_mate_1(rng, spec, solver)
		2:
			state = _generate_mate_2(rng, spec, solver)
		3:
			state = _generate_mate_n_via_retro(rng, spec, solver, 3, MAX_ATTEMPTS_M3)
		_:
			state = _generate_mate_n_via_retro(rng, spec, solver, 4, MAX_ATTEMPTS_M4)

	# Guaranteed fallback if higher depth hit node/attempt cap on a harsh seed
	if state == null:
		var fallback_n: int = maxi(1, target_n - 1)
		while state == null and fallback_n >= 1:
			if fallback_n == 1:
				state = _generate_mate_1(rng, spec, solver)
			elif fallback_n == 2:
				state = _generate_mate_2(rng, spec, solver)
			else:
				state = _generate_mate_n_via_retro(rng, spec, solver, fallback_n, 220)
			if state != null:
				target_n = fallback_n
				break
			fallback_n -= 1

	return {
		"level": int(spec.level),
		"mate_in": target_n,
		"theme_index": int(spec.theme_index),
		"state": state,
	}


static func _generate_mate_1(rng: RandomNumberGenerator, spec: Dictionary, solver: MateSolver) -> ChessState:
	var best_state: ChessState = null
	var best_first_moves: int = 999

	for _attempt in range(MAX_ATTEMPTS_M1):
		var st := _create_board_shape(rng, spec)
		_populate_candidate(rng, st, 1)
		if st.is_in_check(ChessConstants.BLACK) or st.is_in_check(ChessConstants.WHITE):
			continue
		var res := solver.is_exact_mate_in(st, 1, 20000)
		if res.exact:
			if int(res.first_move_count) <= 2:
				return st
			if int(res.first_move_count) < best_first_moves:
				best_first_moves = int(res.first_move_count)
				best_state = st
	return best_state


static func _generate_mate_2(rng: RandomNumberGenerator, spec: Dictionary, solver: MateSolver) -> ChessState:
	var best_state: ChessState = null
	var best_first_moves: int = 999

	for _attempt in range(MAX_ATTEMPTS_M2):
		var st := _create_board_shape(rng, spec)
		_populate_candidate(rng, st, 2)
		if st.is_in_check(ChessConstants.BLACK) or st.is_in_check(ChessConstants.WHITE):
			continue
		var res := solver.is_exact_mate_in(st, 2, 50000)
		if res.exact:
			if int(res.first_move_count) <= 2:
				return st
			if int(res.first_move_count) < best_first_moves:
				best_first_moves = int(res.first_move_count)
				best_state = st

	# Fallback: extend a Mate-in-1 by 1 move
	if best_state == null:
		best_state = _generate_mate_n_via_retro(rng, spec, solver, 2, 160)
	return best_state


static func _generate_mate_n_via_retro(
	rng: RandomNumberGenerator,
	spec: Dictionary,
	solver: MateSolver,
	target_n: int,
	max_attempts: int
) -> ChessState:
	var best_state: ChessState = null
	var best_first_moves: int = 999
	var node_limit: int = 45000 if target_n == 3 else 65000

	for attempt in range(max_attempts):
		var st := _create_board_shape(rng, spec)
		_populate_candidate(rng, st, target_n)
		if st.is_in_check(ChessConstants.BLACK) or st.is_in_check(ChessConstants.WHITE):
			continue

		var probe := solver.find_mate(st, target_n, node_limit)
		if probe.aborted:
			continue

		if probe.found and int(probe.mate_in_moves) == target_n:
			var exact := solver.is_exact_mate_in(st, target_n, node_limit)
			if exact.exact:
				if int(exact.first_move_count) <= 2:
					return st
				if int(exact.first_move_count) < best_first_moves:
					best_first_moves = int(exact.first_move_count)
					best_state = st
		elif probe.found and int(probe.mate_in_moves) == target_n - 1:
			# Targeted retrograde extension from Mate-(N-1) into Mate-N
			var extended := _try_extend_mate(rng, st, int(probe.best_move), solver, target_n, node_limit)
			if extended != null:
				return extended

	return best_state


static func _try_extend_mate(
	rng: RandomNumberGenerator,
	base_state: ChessState,
	key_move: int,
	solver: MateSolver,
	target_n: int,
	node_limit: int
) -> ChessState:
	var key_from: int = ChessConstants.move_from(key_move)
	var key_to: int = ChessConstants.move_to(key_move)
	var key_piece: int = base_state.board[key_from]

	# 1. Try pulling back the key attacking piece (if non-pawn, non-king) to another empty square
	if key_piece != ChessConstants.EMPTY and (key_piece & 7) != ChessConstants.TYPE_PAWN and (key_piece & 7) != ChessConstants.TYPE_KING:
		var empty_sqs: Array[int] = []
		for sq in range(base_state.width * base_state.height):
			if sq != key_to and base_state.is_sq_valid(sq) and base_state.board[sq] == ChessConstants.EMPTY:
				empty_sqs.append(sq)
		_shuffle_ints(rng, empty_sqs)
		for i in range(mini(6, empty_sqs.size())):
			var cand := base_state.clone()
			cand.set_piece(key_from, ChessConstants.EMPTY)
			cand.set_piece(empty_sqs[i], key_piece)
			if cand.is_in_check(ChessConstants.BLACK) or cand.is_in_check(ChessConstants.WHITE):
				continue
			var exact := solver.is_exact_mate_in(cand, target_n, node_limit)
			if exact.exact:
				return cand

	# 2. Try adding a Black defender that guards key_to or sits near Black King
	var tx: int = key_to % base_state.width
	var ty: int = key_to / base_state.width
	var bkx: int = base_state.black_king_sq % base_state.width
	var bky: int = base_state.black_king_sq / base_state.width
	var def_sqs: Array[int] = []
	for sq in range(base_state.width * base_state.height):
		if base_state.is_sq_valid(sq) and base_state.board[sq] == ChessConstants.EMPTY:
			var sx: int = sq % base_state.width
			var sy: int = sq / base_state.width
			if maxi(absi(sx - tx), absi(sy - ty)) <= 2 or maxi(absi(sx - bkx), absi(sy - bky)) <= 2:
				def_sqs.append(sq)
	_shuffle_ints(rng, def_sqs)

	for i in range(mini(6, def_sqs.size())):
		var cand := base_state.clone()
		var pick_sq: int = def_sqs[i]
		var def_types: Array[int] = [ChessConstants.B_PAWN, ChessConstants.B_KNIGHT, ChessConstants.B_BISHOP, ChessConstants.B_ROOK]
		var def_piece: int = def_types[rng.randi_range(0, def_types.size() - 1)]
		var py: int = pick_sq / cand.width
		if def_piece == ChessConstants.B_PAWN and (py == 0 or py == cand.height - 1):
			def_piece = ChessConstants.B_KNIGHT
		cand.set_piece(pick_sq, def_piece)
		if cand.is_in_check(ChessConstants.BLACK) or cand.is_in_check(ChessConstants.WHITE):
			continue
		var exact := solver.is_exact_mate_in(cand, target_n, node_limit)
		if exact.exact:
			return cand

	return null


static func _create_board_shape(rng: RandomNumberGenerator, spec: Dictionary) -> ChessState:
	var w: int = rng.randi_range(int(spec.min_w), int(spec.max_w))
	var h: int = rng.randi_range(int(spec.min_h), int(spec.max_h))
	var full_mask: int = (1 << (w * h)) - 1
	var mask: int = full_mask

	if spec.allow_cutout and rng.randf() < 0.48:
		var pattern: int = rng.randi_range(0, 3)
		var candidate_mask: int = full_mask
		match pattern:
			0:
				# Staircase cutout (like Pocket Chess Screenshot 1)
				var corner: int = rng.randi_range(0, 3)
				for step_y in range(2):
					for step_x in range(2 - step_y):
						var rx: int = step_x if (corner % 2 == 0) else (w - 1 - step_x)
						var ry: int = (h - 1 - step_y) if (corner < 2) else step_y
						candidate_mask &= ~(1 << (ry * w + rx))
			1:
				# Single corner nibble (1x1 or 2x1)
				var corner2: int = rng.randi_range(0, 3)
				var cx: int = 0 if (corner2 % 2 == 0) else (w - 1)
				var cy: int = 0 if (corner2 < 2) else (h - 1)
				candidate_mask &= ~(1 << (cy * w + cx))
				if rng.randf() < 0.5 and w >= 5:
					var nx: int = 1 if cx == 0 else (w - 2)
					candidate_mask &= ~(1 << (cy * w + nx))
			2:
				# Opposite tiny corners
				candidate_mask &= ~(1 << 0)
				candidate_mask &= ~(1 << (w * h - 1))
			_:
				# L-notch on one edge
				var side_x: int = 0 if rng.randf() < 0.5 else (w - 1)
				var mid_y: int = h - 1
				candidate_mask &= ~(1 << (mid_y * w + side_x))
				if h >= 5:
					candidate_mask &= ~(1 << ((mid_y - 1) * w + side_x))

		if _is_mask_connected(w, h, candidate_mask) and _popcount(candidate_mask) >= 11:
			mask = candidate_mask

	return ChessState.new(w, h, mask)


static func _populate_candidate(rng: RandomNumberGenerator, st: ChessState, target_n: int) -> void:
	var valid_sqs: Array[int] = []
	var edge_sqs: Array[int] = []
	for sq in range(st.width * st.height):
		if st.is_sq_valid(sq):
			valid_sqs.append(sq)
			var x: int = sq % st.width
			var y: int = sq / st.width
			if x == 0 or x == st.width - 1 or y == 0 or y == st.height - 1:
				edge_sqs.append(sq)

	# 1. Place Black King (heavily favor edge/corner squares for clean tactical mates)
	var bk_pool: Array[int] = edge_sqs if (not edge_sqs.is_empty() and rng.randf() < 0.85) else valid_sqs
	var bk_sq: int = bk_pool[rng.randi_range(0, bk_pool.size() - 1)]
	st.set_piece(bk_sq, ChessConstants.B_KING)

	var available: Array[int] = []
	for sq in valid_sqs:
		if sq != bk_sq:
			available.append(sq)
	_shuffle_ints(rng, available)

	# 2. Choose White attacking kit based on target_n
	var white_kit: Array[int] = []
	var roll: float = rng.randf()
	if target_n == 1:
		if roll < 0.35:
			white_kit = [ChessConstants.W_QUEEN, ChessConstants.W_PAWN]
		elif roll < 0.65:
			white_kit = [ChessConstants.W_ROOK, ChessConstants.W_ROOK]
		elif roll < 0.85:
			white_kit = [ChessConstants.W_ROOK, ChessConstants.W_BISHOP, ChessConstants.W_PAWN]
		else:
			white_kit = [ChessConstants.W_QUEEN, ChessConstants.W_KNIGHT]
	elif target_n == 2:
		if roll < 0.30:
			white_kit = [ChessConstants.W_QUEEN, ChessConstants.W_ROOK, ChessConstants.W_PAWN]
		elif roll < 0.55:
			white_kit = [ChessConstants.W_QUEEN, ChessConstants.W_KNIGHT]
		elif roll < 0.78:
			white_kit = [ChessConstants.W_ROOK, ChessConstants.W_BISHOP, ChessConstants.W_KNIGHT]
		else:
			white_kit = [ChessConstants.W_ROOK, ChessConstants.W_ROOK, ChessConstants.W_PAWN]
	else:
		if roll < 0.30:
			white_kit = [ChessConstants.W_QUEEN, ChessConstants.W_ROOK, ChessConstants.W_KNIGHT]
		elif roll < 0.55:
			white_kit = [ChessConstants.W_QUEEN, ChessConstants.W_BISHOP, ChessConstants.W_PAWN]
		elif roll < 0.80:
			white_kit = [ChessConstants.W_ROOK, ChessConstants.W_ROOK, ChessConstants.W_BISHOP]
		else:
			white_kit = [ChessConstants.W_ROOK, ChessConstants.W_KNIGHT, ChessConstants.W_BISHOP, ChessConstants.W_PAWN]

	# Optionally include a White King (~25% on Mate in 2+) for realism
	if target_n >= 2 and rng.randf() < 0.25:
		white_kit.append(ChessConstants.W_KING)

	# 3. Choose Black defenders
	var black_kit: Array[int] = []
	var def_count: int = 0
	if target_n == 1:
		def_count = 1 if rng.randf() < 0.45 else 0
	elif target_n == 2:
		def_count = rng.randi_range(1, 2)
	else:
		def_count = rng.randi_range(1, 3)

	var bkx: int = bk_sq % st.width
	var bky: int = bk_sq / st.width

	for _i in range(def_count):
		var d_roll: float = rng.randf()
		if d_roll < 0.50:
			black_kit.append(ChessConstants.B_PAWN)
		elif d_roll < 0.72:
			black_kit.append(ChessConstants.B_ROOK)
		elif d_roll < 0.88:
			black_kit.append(ChessConstants.B_KNIGHT)
		else:
			black_kit.append(ChessConstants.B_BISHOP)

	# Place Black defenders preferentially near Black King
	var near_bk: Array[int] = []
	var far_sqs: Array[int] = []
	for sq in available:
		var dist: int = maxi(absi((sq % st.width) - bkx), absi((sq / st.width) - bky))
		if dist <= 2:
			near_bk.append(sq)
		else:
			far_sqs.append(sq)

	var used := {}
	for bp in black_kit:
		var placed := false
		for sq in near_bk:
			if used.has(sq):
				continue
			var y: int = sq / st.width
			if bp == ChessConstants.B_PAWN and (y == 0 or y == st.height - 1):
				continue
			st.set_piece(sq, bp)
			used[sq] = true
			placed = true
			break
		if not placed:
			for sq in far_sqs:
				if used.has(sq):
					continue
				var y: int = sq / st.width
				if bp == ChessConstants.B_PAWN and (y == 0 or y == st.height - 1):
					continue
				st.set_piece(sq, bp)
				used[sq] = true
				break

	# Place White attackers
	for wp in white_kit:
		for sq in available:
			if used.has(sq):
				continue
			var x: int = sq % st.width
			var y: int = sq / st.width
			if wp == ChessConstants.W_PAWN and (y == 0 or y == st.height - 1):
				continue
			if wp == ChessConstants.W_KING and maxi(absi(x - bkx), absi(y - bky)) <= 1:
				continue
			st.set_piece(sq, wp)
			used[sq] = true
			break

	st.turn = ChessConstants.WHITE
	st.recompute_metadata()


static func _is_mask_connected(w: int, h: int, mask: int) -> bool:
	var start: int = -1
	var total_active: int = 0
	for sq in range(w * h):
		if ((mask >> sq) & 1) == 1:
			total_active += 1
			if start == -1:
				start = sq
	if start == -1:
		return false

	var visited: int = 1 << start
	var queue: Array[int] = [start]
	var count: int = 0
	while not queue.is_empty():
		var cur: int = queue.pop_back()
		count += 1
		var cx: int = cur % w
		var cy: int = cur / w
		for d in ChessConstants.ROOK_DIRS:
			var nx: int = cx + d.x
			var ny: int = cy + d.y
			if nx >= 0 and nx < w and ny >= 0 and ny < h:
				var nsq: int = ny * w + nx
				if ((mask >> nsq) & 1) == 1 and ((visited >> nsq) & 1) == 0:
					visited |= (1 << nsq)
					queue.append(nsq)
	return count == total_active


static func _popcount(n: int) -> int:
	var c: int = 0
	var v: int = n
	while v != 0:
		v &= v - 1
		c += 1
	return c


static func _shuffle_ints(rng: RandomNumberGenerator, arr: Array[int]) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var tmp: int = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp


static func _splitmix64(x: int) -> int:
	var z: int = x + 0x6E3779B97F4A7C15
	z = (z ^ (z >> 30)) * 0x3F58476D1CE4E5B9
	z = (z ^ (z >> 27)) * 0x54D049BB133111EB
	return z ^ (z >> 31)
