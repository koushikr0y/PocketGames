@warning_ignore("integer_division")
class_name KingsStandBoard
extends RefCounted

## Pure state & tactical survival engine for King's Stand (5x6 board):
## Controls 1 White King against waves of advancing Black pieces using real chess
## check/pin threat rules, Royal Shield protection, Knight Leap, and Royal Sweep boons.

const WIDTH: int = 5
const HEIGHT: int = 6
const TOTAL_SQUARES: int = WIDTH * HEIGHT

const BOON_KNIGHT_BOOTS := "knight_boots"
const BOON_ROYAL_SHIELD := "royal_shield"
const BOON_ROYAL_SWEEP := "royal_sweep"

var king_sq: int = 27 # row 5, col 2
var enemies: Array[Dictionary] = [] # [{sq: int, type: int}]
var wave: int = 1
var score: int = 0
var streak: int = 0
var kills_total: int = 0

var shield_charges: int = 1
var leap_charges: int = 1
var sweep_level: int = 0
var leap_armed: bool = false
var undo_used_in_run: bool = false

var in_check: bool = false
var game_over: bool = false
var pending_boons: Array[String] = []

var _last_snapshot: Dictionary = {}
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _init(seed_val: int = 0) -> void:
	if seed_val != 0:
		_rng.seed = seed_val
	else:
		_rng.randomize()
	start_new_run(false)


func start_new_run(randomize_seed: bool = true) -> void:
	if randomize_seed:
		_rng.randomize()
	king_sq = 27
	enemies.clear()
	wave = 1
	score = 0
	streak = 0
	kills_total = 0
	shield_charges = 1
	leap_charges = 1
	sweep_level = 0
	leap_armed = false
	undo_used_in_run = false
	in_check = false
	game_over = false
	pending_boons.clear()
	_last_snapshot.clear()
	_spawn_wave(1)


func clone() -> KingsStandBoard:
	return KingsStandBoard.deserialize(serialize())


func _enemy_map() -> Dictionary:
	var m := {}
	for e in enemies:
		m[int(e["sq"])] = int(e["type"])
	return m


func get_threat_map(ignore_enemy_sq: int = -1, blocker_king_sq: int = -2) -> Dictionary:
	## Returns Dictionary {sq: int -> attacker_count: int} under pure chess rules.
	## Pass ignore_enemy_sq = dest_sq when testing if capturing onto dest_sq is safe.
	## Pass blocker_king_sq = dest_sq (or -1 for no king blocker) for accurate sliding pin rays.
	var k_block: int = king_sq if blocker_king_sq == -2 else blocker_king_sq
	var emap := _enemy_map()
	var threats: Dictionary = {}

	for e in enemies:
		var esq: int = int(e["sq"])
		if esq == ignore_enemy_sq:
			continue
		var etype: int = int(e["type"])
		var ex: int = esq % WIDTH
		var ey: int = esq / WIDTH

		match etype:
			ChessConstants.TYPE_PAWN:
				for dx in [-1, 1]:
					var nx: int = ex + dx
					var ny: int = ey + 1
					if nx >= 0 and nx < WIDTH and ny >= 0 and ny < HEIGHT:
						var nsq := ny * WIDTH + nx
						threats[nsq] = int(threats.get(nsq, 0)) + 1
			ChessConstants.TYPE_KNIGHT:
				for d in ChessConstants.KNIGHT_DIRS:
					var nx: int = ex + d.x
					var ny: int = ey + d.y
					if nx >= 0 and nx < WIDTH and ny >= 0 and ny < HEIGHT:
						var nsq := ny * WIDTH + nx
						threats[nsq] = int(threats.get(nsq, 0)) + 1
			ChessConstants.TYPE_ROOK, ChessConstants.TYPE_BISHOP, ChessConstants.TYPE_QUEEN:
				var dirs: Array[Vector2i] = ChessConstants.ROOK_DIRS
				if etype == ChessConstants.TYPE_BISHOP:
					dirs = ChessConstants.BISHOP_DIRS
				elif etype == ChessConstants.TYPE_QUEEN:
					dirs = ChessConstants.QUEEN_DIRS
				for d in dirs:
					var nx: int = ex + d.x
					var ny: int = ey + d.y
					while nx >= 0 and nx < WIDTH and ny >= 0 and ny < HEIGHT:
						var nsq := ny * WIDTH + nx
						threats[nsq] = int(threats.get(nsq, 0)) + 1
						if nsq == k_block:
							break
						if nsq != ignore_enemy_sq and emap.has(nsq):
							break
						nx += d.x
						ny += d.y
	return threats


func get_legal_king_moves(force_leap: bool = false) -> Array[int]:
	var moves: Array[int] = []
	if game_over or not pending_boons.is_empty():
		return moves

	var use_leap: bool = (force_leap or leap_armed) and leap_charges > 0
	var deltas: Array[Vector2i] = ChessConstants.KNIGHT_DIRS if use_leap else ChessConstants.QUEEN_DIRS
	var kx: int = king_sq % WIDTH
	var ky: int = king_sq / WIDTH

	for d in deltas:
		var nx: int = kx + d.x
		var ny: int = ky + d.y
		if nx < 0 or nx >= WIDTH or ny < 0 or ny >= HEIGHT:
			continue
		var nsq: int = ny * WIDTH + nx
		var threats := get_threat_map(nsq, nsq)
		if not threats.has(nsq):
			moves.append(nsq)
	return moves


func has_any_legal_escape() -> bool:
	if not _safe_moves_for_deltas(ChessConstants.QUEEN_DIRS).is_empty():
		return true
	if leap_charges > 0 and not _safe_moves_for_deltas(ChessConstants.KNIGHT_DIRS).is_empty():
		return true
	return false


func _safe_moves_for_deltas(deltas: Array[Vector2i]) -> Array[int]:
	var out: Array[int] = []
	var kx: int = king_sq % WIDTH
	var ky: int = king_sq / WIDTH
	for d in deltas:
		var nx: int = kx + d.x
		var ny: int = ky + d.y
		if nx < 0 or nx >= WIDTH or ny < 0 or ny >= HEIGHT:
			continue
		var nsq := ny * WIDTH + nx
		if not get_threat_map(nsq, nsq).has(nsq):
			out.append(nsq)
	return out


func can_undo() -> bool:
	return (not undo_used_in_run) and (not _last_snapshot.is_empty()) and pending_boons.is_empty()


func toggle_leap() -> bool:
	if leap_charges <= 0 or game_over or not pending_boons.is_empty():
		return false
	leap_armed = not leap_armed
	return true


func move_king(dest_sq: int) -> Dictionary:
	var legal := get_legal_king_moves()
	if not legal.has(dest_sq):
		return {}

	_last_snapshot = serialize()
	_last_snapshot.erase("snapshot")

	var from_sq: int = king_sq
	var used_leap := leap_armed and leap_charges > 0
	if used_leap:
		leap_charges -= 1
		leap_armed = false

	king_sq = dest_sq
	var captured: Dictionary = {}
	for idx in range(enemies.size() - 1, -1, -1):
		if int(enemies[idx]["sq"]) == dest_sq:
			captured = enemies[idx].duplicate()
			enemies.remove_at(idx)
			break

	var pushed_events: Array[Dictionary] = []
	if not captured.is_empty():
		kills_total += 1
		streak += 1
		var cap_val: int = _piece_score_value(int(captured["type"]))
		var mult: int = mini(4, 1 + (streak - 1) / 3)
		score += cap_val * mult
		if sweep_level > 0 and not enemies.is_empty():
			pushed_events = _apply_royal_sweep(dest_sq)
	else:
		streak = 0

	var wave_cleared := enemies.is_empty()
	var enemy_moves: Array[Dictionary] = []
	var shield_saved := false

	if wave_cleared:
		score += 50 * wave
		in_check = false
		_prepare_boon_draft()
	else:
		enemy_moves = _step_enemies()
		var threats_now := get_threat_map(-1, king_sq)
		in_check = threats_now.has(king_sq)
		if not has_any_legal_escape():
			if shield_charges > 0:
				shield_charges -= 1
				shield_saved = true
				_absorb_check_with_shield()
				threats_now = get_threat_map(-1, king_sq)
				in_check = threats_now.has(king_sq)
				game_over = not has_any_legal_escape()
			else:
				game_over = true
		elif in_check and _safe_moves_for_deltas(ChessConstants.QUEEN_DIRS).is_empty() and leap_charges > 0:
			# Auto-arm Knight Leap when regular king moves are completely sealed so player clearly sees the escape!
			leap_armed = true

	return {
		"from_sq": from_sq,
		"to_sq": dest_sq,
		"used_leap": used_leap,
		"captured": captured,
		"pushed": pushed_events,
		"enemy_moves": enemy_moves,
		"wave_cleared": wave_cleared,
		"in_check": in_check,
		"shield_saved": shield_saved,
		"game_over": game_over,
	}


func apply_boon(boon_id: String) -> bool:
	if not pending_boons.has(boon_id):
		return false
	match boon_id:
		BOON_KNIGHT_BOOTS:
			leap_charges = mini(5, leap_charges + 2)
		BOON_ROYAL_SHIELD:
			shield_charges = mini(3, shield_charges + 1)
		BOON_ROYAL_SWEEP:
			sweep_level = mini(2, sweep_level + 1)
	pending_boons.clear()
	wave += 1
	_spawn_wave(wave)
	return true


func undo_last_move() -> bool:
	if not can_undo():
		return false
	var restored := KingsStandBoard.deserialize(_last_snapshot)
	king_sq = restored.king_sq
	enemies = restored.enemies.duplicate(true)
	wave = restored.wave
	score = restored.score
	streak = restored.streak
	kills_total = restored.kills_total
	shield_charges = restored.shield_charges
	leap_charges = restored.leap_charges
	sweep_level = restored.sweep_level
	leap_armed = restored.leap_armed
	in_check = restored.in_check
	game_over = false
	pending_boons = restored.pending_boons.duplicate()
	undo_used_in_run = true
	_last_snapshot.clear()
	return true


func _apply_royal_sweep(center_sq: int) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	var cx: int = center_sq % WIDTH
	var cy: int = center_sq / WIDTH
	var emap := _enemy_map()
	for e in enemies:
		var esq: int = int(e["sq"])
		var ex: int = esq % WIDTH
		var ey: int = esq / WIDTH
		var dx: int = ex - cx
		var dy: int = ey - cy
		if absi(dx) + absi(dy) == 1:
			var nx: int = ex + dx
			var ny: int = ey + dy
			if nx >= 0 and nx < WIDTH and ny >= 0 and ny < HEIGHT:
				var push_sq := ny * WIDTH + nx
				if push_sq != king_sq and not emap.has(push_sq):
					emap.erase(esq)
					emap[push_sq] = int(e["type"])
					e["sq"] = push_sq
					events.append({"from_sq": esq, "to_sq": push_sq})
	return events


func _absorb_check_with_shield() -> void:
	# Eliminate the closest enemy that is actually attacking king_sq so Shield always rescues the King.
	var kx: int = king_sq % WIDTH
	var ky: int = king_sq / WIDTH
	var emap := _enemy_map()
	var best_attacker_idx: int = -1
	var best_attacker_dist: int = 999
	var fallback_idx: int = -1
	var fallback_dist: int = 999
	for idx in range(enemies.size()):
		var esq: int = int(enemies[idx]["sq"])
		var etype: int = int(enemies[idx]["type"])
		var d: int = absi((esq % WIDTH) - kx) + absi((esq / WIDTH) - ky)
		if d < fallback_dist:
			fallback_dist = d
			fallback_idx = idx
		if _does_enemy_attack(esq, etype, king_sq, emap) and d < best_attacker_dist:
			best_attacker_dist = d
			best_attacker_idx = idx
	var rem_idx: int = best_attacker_idx if best_attacker_idx >= 0 else fallback_idx
	if rem_idx >= 0:
		enemies.remove_at(rem_idx)


func _does_enemy_attack(esq: int, etype: int, target_sq: int, emap: Dictionary) -> bool:
	var ex: int = esq % WIDTH
	var ey: int = esq / WIDTH
	var tx: int = target_sq % WIDTH
	var ty: int = target_sq / WIDTH
	match etype:
		ChessConstants.TYPE_PAWN:
			return ty == ey + 1 and absi(tx - ex) == 1
		ChessConstants.TYPE_KNIGHT:
			var dx := absi(tx - ex)
			var dy := absi(ty - ey)
			return (dx == 1 and dy == 2) or (dx == 2 and dy == 1)
		ChessConstants.TYPE_ROOK, ChessConstants.TYPE_BISHOP, ChessConstants.TYPE_QUEEN:
			var dirs: Array[Vector2i] = ChessConstants.ROOK_DIRS
			if etype == ChessConstants.TYPE_BISHOP:
				dirs = ChessConstants.BISHOP_DIRS
			elif etype == ChessConstants.TYPE_QUEEN:
				dirs = ChessConstants.QUEEN_DIRS
			for d in dirs:
				var nx: int = ex + d.x
				var ny: int = ey + d.y
				while nx >= 0 and nx < WIDTH and ny >= 0 and ny < HEIGHT:
					var nsq := ny * WIDTH + nx
					if nsq == target_sq:
						return true
					if emap.has(nsq):
						break
					nx += d.x
					ny += d.y
	return false


func _step_enemies() -> Array[Dictionary]:
	var moves_out: Array[Dictionary] = []
	if enemies.is_empty():
		return moves_out

	var kx: int = king_sq % WIDTH
	var ky: int = king_sq / WIDTH

	# Order closest enemies first so front-line threats advance coherently
	var order: Array[int] = []
	for i in range(enemies.size()):
		order.append(i)
	order.sort_custom(func(a, b):
		var sa: int = int(enemies[a]["sq"])
		var sb: int = int(enemies[b]["sq"])
		var da: int = absi((sa % WIDTH) - kx) + absi((sa / WIDTH) - ky)
		var db: int = absi((sb % WIDTH) - kx) + absi((sb / WIDTH) - ky)
		return da < db
	)

	var step_budget: int = mini(enemies.size(), 1 + int(wave >= 3) + int(wave >= 6))
	var emap := _enemy_map()

	for k in range(step_budget):
		var e_idx: int = order[k]
		var e: Dictionary = enemies[e_idx]
		var cur_sq: int = int(e["sq"])
		var cur_type: int = int(e["type"])
		var cands := _enemy_step_candidates(cur_sq, cur_type, emap)
		if cands.is_empty():
			continue

		var best_sq: int = -1
		var best_score: float = -1e9
		for csq in cands:
			var cx: int = csq % WIDTH
			var cy: int = csq / WIDTH
			var dist: float = float(absi(cx - kx) + absi(cy - ky))
			var sc: float = -dist * 10.0 + _rng.randf_range(-0.6, 0.6)
			if cur_type == ChessConstants.TYPE_PAWN and cy == HEIGHT - 1:
				sc += 4.0
			if sc > best_score:
				best_score = sc
				best_sq = csq

		if best_sq >= 0 and best_sq != cur_sq:
			emap.erase(cur_sq)
			var new_type: int = cur_type
			var promoted := false
			if cur_type == ChessConstants.TYPE_PAWN and (best_sq / WIDTH) == HEIGHT - 1:
				new_type = ChessConstants.TYPE_QUEEN if wave >= 5 else ChessConstants.TYPE_ROOK
				e["type"] = new_type
				promoted = true
			e["sq"] = best_sq
			emap[best_sq] = new_type
			moves_out.append({
				"from_sq": cur_sq,
				"to_sq": best_sq,
				"new_type": new_type,
				"promoted": promoted,
			})
	return moves_out


func _enemy_step_candidates(sq: int, ptype: int, emap: Dictionary) -> Array[int]:
	var out: Array[int] = []
	var ex: int = sq % WIDTH
	var ey: int = sq / WIDTH
	match ptype:
		ChessConstants.TYPE_PAWN:
			var ny: int = ey + 1
			if ny < HEIGHT:
				var nsq := ny * WIDTH + ex
				if nsq != king_sq and not emap.has(nsq):
					out.append(nsq)
		ChessConstants.TYPE_KNIGHT:
			for d in ChessConstants.KNIGHT_DIRS:
				var nx: int = ex + d.x
				var ny: int = ey + d.y
				if nx >= 0 and nx < WIDTH and ny >= 0 and ny < HEIGHT:
					var nsq := ny * WIDTH + nx
					if nsq != king_sq and not emap.has(nsq):
						out.append(nsq)
		ChessConstants.TYPE_BISHOP, ChessConstants.TYPE_ROOK, ChessConstants.TYPE_QUEEN:
			var dirs: Array[Vector2i] = ChessConstants.ROOK_DIRS
			if ptype == ChessConstants.TYPE_BISHOP:
				dirs = ChessConstants.BISHOP_DIRS
			elif ptype == ChessConstants.TYPE_QUEEN:
				dirs = ChessConstants.QUEEN_DIRS
			for d in dirs:
				for step in range(1, 3): # Advance up to 2 tiles per turn so ranged pieces feel fair on a 5x6 grid
					var nx: int = ex + d.x * step
					var ny: int = ey + d.y * step
					if nx < 0 or nx >= WIDTH or ny < 0 or ny >= HEIGHT:
						break
					var nsq := ny * WIDTH + nx
					if nsq == king_sq or emap.has(nsq):
						break
					out.append(nsq)
	return out


func _spawn_wave(w: int) -> void:
	enemies.clear()
	var kx: int = king_sq % WIDTH
	var ky: int = king_sq / WIDTH

	var count: int = mini(7, 2 + ((w + 1) / 2))
	var pool := _wave_enemy_pool(w)

	var candidate_sqs: Array[int] = []
	for sq in range(WIDTH * 3): # Top 3 rows
		var sx: int = sq % WIDTH
		var sy: int = sq / WIDTH
		var cheb: int = maxi(absi(sx - kx), absi(sy - ky))
		if cheb >= 2:
			candidate_sqs.append(sq)

	for i in range(candidate_sqs.size() - 1, 0, -1):
		var j := _rng.randi_range(0, i)
		var tmp := candidate_sqs[i]
		candidate_sqs[i] = candidate_sqs[j]
		candidate_sqs[j] = tmp

	for sq in candidate_sqs:
		if enemies.size() >= count:
			break
		var etype: int = pool[enemies.size() % pool.size()]
		enemies.append({"sq": sq, "type": etype})
		# Ensure freshly spawned piece doesn't put King in instant check on wave start
		if get_threat_map(-1, king_sq).has(king_sq):
			enemies.pop_back()

	if enemies.is_empty():
		var safe_sq: int = 0 if king_sq != 0 and absi(kx - 0) >= 2 else (WIDTH - 1)
		enemies.append({"sq": safe_sq, "type": ChessConstants.TYPE_PAWN})
	in_check = get_threat_map(-1, king_sq).has(king_sq)


func _wave_enemy_pool(w: int) -> Array[int]:
	if w == 1:
		return [ChessConstants.TYPE_PAWN, ChessConstants.TYPE_PAWN, ChessConstants.TYPE_KNIGHT]
	if w == 2:
		return [ChessConstants.TYPE_PAWN, ChessConstants.TYPE_KNIGHT, ChessConstants.TYPE_BISHOP]
	if w <= 4:
		return [ChessConstants.TYPE_PAWN, ChessConstants.TYPE_KNIGHT, ChessConstants.TYPE_BISHOP, ChessConstants.TYPE_ROOK]
	return [ChessConstants.TYPE_KNIGHT, ChessConstants.TYPE_BISHOP, ChessConstants.TYPE_ROOK, ChessConstants.TYPE_QUEEN, ChessConstants.TYPE_PAWN]


func _prepare_boon_draft() -> void:
	pending_boons = [BOON_KNIGHT_BOOTS, BOON_ROYAL_SHIELD, BOON_ROYAL_SWEEP]


func _piece_score_value(ptype: int) -> int:
	match ptype:
		ChessConstants.TYPE_PAWN:
			return 10
		ChessConstants.TYPE_KNIGHT:
			return 25
		ChessConstants.TYPE_BISHOP:
			return 30
		ChessConstants.TYPE_ROOK:
			return 45
		ChessConstants.TYPE_QUEEN:
			return 80
	return 15


func serialize() -> Dictionary:
	return {
		"king_sq": king_sq,
		"enemies": enemies.duplicate(true),
		"wave": wave,
		"score": score,
		"streak": streak,
		"kills_total": kills_total,
		"shield_charges": shield_charges,
		"leap_charges": leap_charges,
		"sweep_level": sweep_level,
		"leap_armed": leap_armed,
		"undo_used_in_run": undo_used_in_run,
		"in_check": in_check,
		"game_over": game_over,
		"pending_boons": pending_boons.duplicate(),
	}


static func deserialize(d: Dictionary) -> KingsStandBoard:
	var b := KingsStandBoard.new(1)
	b.king_sq = clampi(int(d.get("king_sq", 27)), 0, TOTAL_SQUARES - 1)
	b.enemies.clear()
	var e_raw: Variant = d.get("enemies", [])
	if e_raw is Array:
		for item in e_raw:
			if item is Dictionary:
				b.enemies.append({
					"sq": int(item.get("sq", 0)),
					"type": int(item.get("type", ChessConstants.TYPE_PAWN)),
				})
	b.wave = maxi(1, int(d.get("wave", 1)))
	b.score = maxi(0, int(d.get("score", 0)))
	b.streak = maxi(0, int(d.get("streak", 0)))
	b.kills_total = maxi(0, int(d.get("kills_total", 0)))
	b.shield_charges = maxi(0, int(d.get("shield_charges", 0)))
	b.leap_charges = maxi(0, int(d.get("leap_charges", 0)))
	b.sweep_level = maxi(0, int(d.get("sweep_level", 0)))
	b.leap_armed = bool(d.get("leap_armed", false))
	b.undo_used_in_run = bool(d.get("undo_used_in_run", false))
	b.in_check = bool(d.get("in_check", false))
	b.game_over = bool(d.get("game_over", false))
	b.pending_boons.clear()
	var p_raw: Variant = d.get("pending_boons", [])
	if p_raw is Array:
		for item in p_raw:
			b.pending_boons.append(str(item))
	return b
