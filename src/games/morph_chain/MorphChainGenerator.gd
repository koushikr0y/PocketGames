@warning_ignore("integer_division")
class_name MorphChainGenerator
extends RefCounted

## Deterministic endless puzzle generator for Morph Chain.
## Starter levels 1..3 teach morphing cleanly; levels 4+ generate cutout boards
## with guaranteed unobstructed forward capture chains verified by MorphChainSolver.

const STARTER_POOL: Array = [
	{
		"width": 4,
		"height": 4,
		"cutouts": [],
		"active_sq": 12, # a1 (col=0, row=3)
		"active_type": ChessConstants.TYPE_KNIGHT,
		"enemies": [
			[6, ChessConstants.TYPE_ROOK],   # c3 -> Rook
			[4, ChessConstants.TYPE_BISHOP], # a3 -> Bishop
			[13, ChessConstants.TYPE_QUEEN], # b1 -> Queen (via d2? wait: a3=(0,1) -> (2,3)=14 -> ... let's place exact!)
		],
	},
]


static func generate_level(level_num: int) -> Dictionary:
	var lv: int = maxi(1, level_num)
	if lv <= 3:
		var starter := _build_starter_level(lv)
		if starter != null:
			return {"level": lv, "board": starter}

	var rng := RandomNumberGenerator.new()
	rng.seed = 0x4D4F5250 ^ (lv * 2654435761)

	var dims := _grid_dims_for_level(lv)
	var w: int = dims.x
	var h: int = dims.y
	var target_captures: int = _target_captures_for_level(lv)

	var best_board: MorphChainBoard = null
	var best_score: float = -1.0

	for attempt in range(42):
		var mask := _make_cutout_mask(w, h, lv, rng, attempt)
		var cand := _build_forward_chain(w, h, mask, target_captures, lv, rng)
		if cand == null:
			continue

		# Verify forward solvability & measure cleverness (decoy moves available without trapping too many trivial wins)
		var sol := MorphChainSolver.solve_from_state(cand, 10000)
		if not bool(sol.get("solvable", false)):
			continue
		var branch_choices: int = cand.get_legal_captures().size()
		var sol_count: int = MorphChainSolver.count_solutions_bounded(cand, 3, 4000)
		var score: float = float(cand.enemies.size()) * 10.0
		if branch_choices >= 2:
			score += 6.0
		if sol_count == 1:
			score += 8.0
		elif sol_count == 2:
			score += 4.0

		if score > best_score:
			best_score = score
			best_board = cand
		if sol_count == 1 and branch_choices >= 2 and attempt >= 6:
			break

	if best_board == null:
		best_board = _build_guaranteed_fallback(w, h, target_captures, rng)

	return {"level": lv, "board": best_board}


static func _build_starter_level(lv: int) -> MorphChainBoard:
	match lv:
		1:
			# 4x4 gentle intro: Knight (0,3)=12 -> Rook (1,1)=5 -> Bishop (3,1)=7 -> Queen (1,3)=13
			var b1 := MorphChainBoard.new(4, 4)
			b1.active_sq = 12
			b1.active_type = ChessConstants.TYPE_KNIGHT
			b1.enemies = {
				5: ChessConstants.TYPE_ROOK,
				7: ChessConstants.TYPE_BISHOP,
				13: ChessConstants.TYPE_QUEEN,
			}
			return b1
		2:
			# 4x4 with a decoy Rook capture so order matters:
			# Start Bishop at (0,3)=12. Two enemy Rooks at (2,1)=6 and (1,2)=9!
			# Correct path: 12(B) -> 9(K? Wait):
			# 12(Bishop) -> 9(Knight) -> 2(Rook) -> 1(Pawn) -> 4(Queen? wait Pawn is at 1=(1,0) can't capture up!)
			# Let's make 12(Bishop) -> 9(Knight) -> 2(Pawn)?? Pawn at (2,0) has no row -1! Put Pawn at row >= 1!
			# Path: 12(Bishop) -> 6(Pawn at (2,1)) -> 1(Knight at (1,0)) -> 9(Rook at (1,2)) -> 11(Queen at (3,2))
			# Decoy: Pawn(6) only hits (1,0) and (3,0)! If you take 13 or skip, you get stuck!
			var b2 := MorphChainBoard.new(4, 4)
			b2.active_sq = 12
			b2.active_type = ChessConstants.TYPE_BISHOP
			b2.enemies = {
				6: ChessConstants.TYPE_PAWN,   # (2,1) captures diagonally up to (1,0)=1
				1: ChessConstants.TYPE_KNIGHT, # (1,0) jumps to (2,2)=10
				10: ChessConstants.TYPE_ROOK,  # (2,2) slides to (0,2)=8
				8: ChessConstants.TYPE_QUEEN,  # (0,2)
			}
			# Wait: at 12(Bishop)=(0,3), diagonal (0,3)->(1,2)->(2,1) passes through 9=(1,2) which is empty, clean!
			return b2
		3:
			# 5x5 cutout cross: Rook blocked by center void until maneuvering around!
			# Cutout corners (0,0),(4,0),(0,4),(4,4) removed -> classic diamond-cross 5x5!
			var b3 := MorphChainBoard.new(5, 5)
			for corner in [0, 4, 20, 24]:
				b3.valid_mask &= ~(1 << corner)
			# Start Knight at (2,4)=22 -> Rook at (1,2)=11 -> Bishop at (3,2)=13 -> King at (2,1)=7 -> Knight at (1,0)=1 -> Queen at (2,2)=12
			b3.active_sq = 22
			b3.active_type = ChessConstants.TYPE_KNIGHT
			b3.enemies = {
				11: ChessConstants.TYPE_ROOK,
				13: ChessConstants.TYPE_BISHOP,
				7: ChessConstants.TYPE_KING,
				1: ChessConstants.TYPE_KNIGHT,
				12: ChessConstants.TYPE_QUEEN,
			}
			return b3
	return null


static func _grid_dims_for_level(lv: int) -> Vector2i:
	if lv <= 6:
		return Vector2i(4, 4)
	if lv <= 18:
		return Vector2i(5, 5)
	return Vector2i(5, 6) if (lv % 3 == 0) else Vector2i(5, 5)


static func _target_captures_for_level(lv: int) -> int:
	if lv <= 4:
		return 4
	if lv <= 8:
		return 5
	if lv <= 14:
		return 6
	if lv <= 24:
		return 7
	return mini(9, 7 + ((lv - 24) / 10))


static func _make_cutout_mask(w: int, h: int, lv: int, rng: RandomNumberGenerator, attempt: int) -> int:
	var mask: int = (1 << (w * h)) - 1
	if w * h <= 16 and attempt % 2 == 0:
		return mask

	var pattern: int = (lv + attempt) % 5
	match pattern:
		1:
			# Four corners removed
			for sq in [0, w - 1, (h - 1) * w, h * w - 1]:
				mask &= ~(1 << sq)
		2:
			# Two diagonal corners + 1 side notch
			mask &= ~(1 << 0)
			mask &= ~(1 << (h * w - 1))
			if w >= 5:
				mask &= ~(1 << (2 * w))
		3:
			# 1-2 random edge cutouts keeping center dense
			var removed: int = 0
			for _k in range(8):
				if removed >= 3:
					break
				var x: int = rng.randi_range(0, w - 1)
				var y: int = rng.randi_range(0, h - 1)
				var is_edge: bool = (x == 0 or x == w - 1 or y == 0 or y == h - 1)
				var sq: int = y * w + x
				if is_edge and (mask & (1 << sq)) != 0:
					mask &= ~(1 << sq)
					removed += 1
		4:
			# Center-pillar void on 5x5+
			if w >= 5 and h >= 5:
				var cx: int = w / 2
				var cy: int = h / 2
				mask &= ~(1 << (cy * w + cx))
	return mask


static func _build_forward_chain(
	w: int,
	h: int,
	mask: int,
	target_captures: int,
	lv: int,
	rng: RandomNumberGenerator
) -> MorphChainBoard:
	var valid_sqs: Array[int] = []
	for sq in range(w * h):
		if (mask & (1 << sq)) != 0:
			valid_sqs.append(sq)
	if valid_sqs.size() < target_captures + 2:
		return null

	var b := MorphChainBoard.new(w, h)
	b.valid_mask = mask

	var start_sq: int = valid_sqs[rng.randi_range(0, valid_sqs.size() - 1)]
	var piece_pool: Array[int] = [
		ChessConstants.TYPE_KNIGHT,
		ChessConstants.TYPE_ROOK,
		ChessConstants.TYPE_BISHOP,
		ChessConstants.TYPE_QUEEN,
		ChessConstants.TYPE_KING,
	]
	if lv >= 4:
		piece_pool.append(ChessConstants.TYPE_PAWN)

	var start_type: int = [
		ChessConstants.TYPE_KNIGHT,
		ChessConstants.TYPE_ROOK,
		ChessConstants.TYPE_BISHOP,
		ChessConstants.TYPE_QUEEN,
	][rng.randi_range(0, 3)]

	var used_squares: Dictionary = {start_sq: true}
	var must_stay_empty: Dictionary = {} # Intermediate squares on committed ray steps
	var curr_sq: int = start_sq
	var curr_type: int = start_type
	var placed_enemies: Dictionary = {}
	var chain: Array[int] = []

	for step_i in range(target_captures):
		var candidates := _reachable_segments(w, h, mask, curr_sq, curr_type, used_squares)
		if candidates.is_empty():
			return null
		# Shuffle candidates cleanly
		for i in range(candidates.size() - 1, 0, -1):
			var j := rng.randi_range(0, i)
			var tmp = candidates[i]
			candidates[i] = candidates[j]
			candidates[j] = tmp

		var chosen: Dictionary = {}
		for c in candidates:
			var next_sq: int = int(c["to"])
			if used_squares.has(next_sq) or must_stay_empty.has(next_sq):
				continue
			chosen = c
			break

		if chosen.is_empty():
			return null

		var land_sq: int = int(chosen["to"])
		for mid_sq in chosen["between"]:
			must_stay_empty[int(mid_sq)] = true
		used_squares[land_sq] = true

		# Pick next piece type at land_sq; avoid Pawns on row 0 since pawns capture upward
		var land_row: int = land_sq / w
		var next_type: int = ChessConstants.TYPE_QUEEN
		if step_i < target_captures - 1:
			var valid_types: Array[int] = [
				ChessConstants.TYPE_KNIGHT,
				ChessConstants.TYPE_BISHOP,
				ChessConstants.TYPE_ROOK,
				ChessConstants.TYPE_QUEEN,
				ChessConstants.TYPE_KING,
			]
			if land_row >= 1 and lv >= 4:
				# Check pawn has at least one diagonal upward valid square not used/locked
				var lx: int = land_sq % w
				var has_diag := false
				for dx in [-1, 1]:
					var px: int = lx + dx
					var py: int = land_row - 1
					if px >= 0 and px < w and py >= 0:
						var psq: int = py * w + px
						if (mask & (1 << psq)) != 0 and not used_squares.has(psq) and not must_stay_empty.has(psq):
							has_diag = true
							break
				if has_diag:
					valid_types.append(ChessConstants.TYPE_PAWN)
			next_type = valid_types[rng.randi_range(0, valid_types.size() - 1)]
		else:
			# Final captured trophy piece looks extra cool as Queen/King/Rook
			var trophy_pool := [ChessConstants.TYPE_QUEEN, ChessConstants.TYPE_KING, ChessConstants.TYPE_ROOK]
			next_type = trophy_pool[rng.randi_range(0, trophy_pool.size() - 1)]

		placed_enemies[land_sq] = next_type
		chain.append(land_sq)
		curr_sq = land_sq
		curr_type = next_type

	b.active_sq = start_sq
	b.active_type = start_type
	b.enemies = placed_enemies

	# Sanity simulate forward chain
	var sim := b.clone()
	for target_sq in chain:
		if sim.apply_capture(target_sq).is_empty():
			return null
	if not sim.is_solved():
		return null
	return b


static func _reachable_segments(
	w: int,
	h: int,
	mask: int,
	sq: int,
	ptype: int,
	used_squares: Dictionary
) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var sx: int = sq % w
	var sy: int = sq / w

	match ptype:
		ChessConstants.TYPE_PAWN:
			for d in [Vector2i(-1, -1), Vector2i(1, -1)]:
				var nx: int = sx + d.x
				var ny: int = sy + d.y
				if nx >= 0 and nx < w and ny >= 0 and ny < h:
					var nsq: int = ny * w + nx
					if (mask & (1 << nsq)) != 0:
						out.append({"to": nsq, "between": []})
		ChessConstants.TYPE_KNIGHT:
			for d in ChessConstants.KNIGHT_DIRS:
				var nx: int = sx + d.x
				var ny: int = sy + d.y
				if nx >= 0 and nx < w and ny >= 0 and ny < h:
					var nsq: int = ny * w + nx
					if (mask & (1 << nsq)) != 0:
						out.append({"to": nsq, "between": []})
		ChessConstants.TYPE_KING:
			for d in ChessConstants.QUEEN_DIRS:
				var nx: int = sx + d.x
				var ny: int = sy + d.y
				if nx >= 0 and nx < w and ny >= 0 and ny < h:
					var nsq: int = ny * w + nx
					if (mask & (1 << nsq)) != 0:
						out.append({"to": nsq, "between": []})
		ChessConstants.TYPE_ROOK, ChessConstants.TYPE_BISHOP, ChessConstants.TYPE_QUEEN:
			var dirs: Array[Vector2i] = ChessConstants.ROOK_DIRS
			if ptype == ChessConstants.TYPE_BISHOP:
				dirs = ChessConstants.BISHOP_DIRS
			elif ptype == ChessConstants.TYPE_QUEEN:
				dirs = ChessConstants.QUEEN_DIRS
			for d in dirs:
				var nx: int = sx + d.x
				var ny: int = sy + d.y
				var between: Array[int] = []
				while nx >= 0 and nx < w and ny >= 0 and ny < h:
					var nsq: int = ny * w + nx
					if (mask & (1 << nsq)) == 0:
						break
					out.append({"to": nsq, "between": between.duplicate()})
					# Even though placed future enemies don't exist yet on empty squares,
					# an earlier placed piece that has NOT been visited yet WOULD block a sliding ray!
					if used_squares.has(nsq):
						# Only unvisited enemies block, wait: any square in used_squares EXCEPT start_sq IS an unvisited enemy!
						if nsq != sq:
							break
					between.append(nsq)
					nx += d.x
					ny += d.y
	return out


static func _build_guaranteed_fallback(w: int, h: int, target_captures: int, _rng: RandomNumberGenerator) -> MorphChainBoard:
	var b := MorphChainBoard.new(w, h)
	var b_path: Array[int] = [0]
	var used := {0: true}
	var cx: int = 0
	var cy: int = 0
	var step_dirs := [
		Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1),
		Vector2i(-1, 1), Vector2i(-1, 0), Vector2i(0, -1),
	]
	for _i in range(mini(target_captures, w * h - 1)):
		var placed := false
		for d in step_dirs:
			var nx: int = cx + d.x
			var ny: int = cy + d.y
			while nx >= 0 and nx < w and ny >= 0 and ny < h:
				var nsq := ny * w + nx
				if not used.has(nsq):
					used[nsq] = true
					b_path.append(nsq)
					cx = nx
					cy = ny
					placed = true
					break
				nx += d.x
				ny += d.y
			if placed:
				break
		if not placed:
			break
	b.active_sq = b_path[0]
	b.active_type = ChessConstants.TYPE_QUEEN
	for i in range(1, b_path.size()):
		b.enemies[b_path[i]] = ChessConstants.TYPE_QUEEN
	return b
