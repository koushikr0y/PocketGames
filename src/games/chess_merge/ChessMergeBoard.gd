@warning_ignore("integer_division")
class_name ChessMergeBoard
extends RefCounted

## Pure 4x4 Chess Merge (2048 Piece Climb) game state and move logic.
## Climbs 11 chess ranks: White Pawn..King (2..64) -> Obsidian Knight..Emperor King (128..2048).

const GRID_SIZE: int = 4
const CELL_COUNT: int = 16
const MAX_TIER: int = 11

const TIER_INFO: Array[Dictionary] = [
	{ "value": 0,    "name": "Empty",        "piece": ChessConstants.EMPTY,    "glow": Color(0, 0, 0, 0) },
	{ "value": 2,    "name": "Pawn",         "piece": ChessConstants.W_PAWN,   "glow": Color(0, 0, 0, 0) },
	{ "value": 4,    "name": "Knight",       "piece": ChessConstants.W_KNIGHT, "glow": Color("fff4cf") },
	{ "value": 8,    "name": "Bishop",       "piece": ChessConstants.W_BISHOP, "glow": Color("ffe08c") },
	{ "value": 16,   "name": "Rook",         "piece": ChessConstants.W_ROOK,   "glow": Color("ffc44d") },
	{ "value": 32,   "name": "Queen",        "piece": ChessConstants.W_QUEEN,  "glow": Color("ff9e3d") },
	{ "value": 64,   "name": "White King",   "piece": ChessConstants.W_KING,   "glow": Color("58d5ff") },
	{ "value": 128,  "name": "Dark Knight",  "piece": ChessConstants.B_KNIGHT, "glow": Color("38bdf8") },
	{ "value": 256,  "name": "Dark Bishop",  "piece": ChessConstants.B_BISHOP, "glow": Color("818cf8") },
	{ "value": 512,  "name": "Dark Rook",    "piece": ChessConstants.B_ROOK,   "glow": Color("c084fc") },
	{ "value": 1024, "name": "Dark Queen",   "piece": ChessConstants.B_QUEEN,  "glow": Color("fb7185") },
	{ "value": 2048, "name": "Emperor King", "piece": ChessConstants.B_KING,   "glow": Color("ffd54f") },
]

var cells: PackedInt32Array = PackedInt32Array()
var score: int = 0
var best_tile_tier: int = 1
var move_count: int = 0


func _init() -> void:
	cells.resize(CELL_COUNT)
	cells.fill(0)


static func tier_info(tier: int) -> Dictionary:
	return TIER_INFO[clampi(tier, 0, MAX_TIER)]


static func tier_value(tier: int) -> int:
	return int(tier_info(tier).value)


static func tier_name(tier: int) -> String:
	return str(tier_info(tier).name)


static func tier_piece_code(tier: int) -> int:
	return int(tier_info(tier).piece)


static func tier_glow_color(tier: int) -> Color:
	return tier_info(tier).glow


func clone() -> ChessMergeBoard:
	var copy := ChessMergeBoard.new()
	copy.cells = cells.duplicate()
	copy.score = score
	copy.best_tile_tier = best_tile_tier
	copy.move_count = move_count
	return copy


func reset(rng: RandomNumberGenerator = null) -> void:
	var r := rng if rng != null else _default_rng()
	cells.fill(0)
	score = 0
	best_tile_tier = 1
	move_count = 0
	spawn_random_tile(r)
	spawn_random_tile(r)
	_recompute_best_tier()


func spawn_random_tile(rng: RandomNumberGenerator = null) -> Dictionary:
	var empties: Array[int] = []
	for sq in range(CELL_COUNT):
		if cells[sq] == 0:
			empties.append(sq)
	if empties.is_empty():
		return {}
	var r := rng if rng != null else _default_rng()
	var sq: int = empties[r.randi_range(0, empties.size() - 1)]
	var tier: int = 2 if r.randf() < 0.12 else 1
	cells[sq] = tier
	if tier > best_tile_tier:
		best_tile_tier = tier
	return { "sq": sq, "tier": tier }


func slide(dir: Vector2i, rng: RandomNumberGenerator = null) -> Dictionary:
	if dir == Vector2i.ZERO:
		return { "changed": false }

	var new_cells := PackedInt32Array()
	new_cells.resize(CELL_COUNT)
	new_cells.fill(0)

	var slides: Array[Dictionary] = []
	var merges: Array[Dictionary] = []
	var raw_points: int = 0
	var max_merged_tier: int = 0
	var prev_best_tier: int = best_tile_tier

	for line_idx in range(GRID_SIZE):
		var line_sqs := _line_indices(dir, line_idx)
		var items: Array[Dictionary] = []
		for sq in line_sqs:
			if cells[sq] > 0:
				items.append({ "sq": sq, "tier": cells[sq] })

		var write_i: int = 0
		var k: int = 0
		while k < items.size():
			var cur: Dictionary = items[k]
			var dest_sq: int = line_sqs[write_i]
			if k + 1 < items.size() and int(items[k + 1].tier) == int(cur.tier) and int(cur.tier) < MAX_TIER:
				var partner: Dictionary = items[k + 1]
				var next_tier: int = int(cur.tier) + 1
				var pts: int = tier_value(next_tier)
				new_cells[dest_sq] = next_tier
				raw_points += pts
				max_merged_tier = maxi(max_merged_tier, next_tier)
				slides.append({ "from_sq": int(cur.sq), "to_sq": dest_sq, "tier": int(cur.tier), "consumed": false })
				slides.append({ "from_sq": int(partner.sq), "to_sq": dest_sq, "tier": int(partner.tier), "consumed": true })
				merges.append({ "sq": dest_sq, "new_tier": next_tier, "points": pts })
				k += 2
				write_i += 1
			else:
				new_cells[dest_sq] = int(cur.tier)
				if int(cur.sq) != dest_sq:
					slides.append({ "from_sq": int(cur.sq), "to_sq": dest_sq, "tier": int(cur.tier), "consumed": false })
				k += 1
				write_i += 1

	var changed: bool = false
	for sq in range(CELL_COUNT):
		if new_cells[sq] != cells[sq]:
			changed = true
			break

	if not changed:
		return { "changed": false }

	cells = new_cells
	move_count += 1
	var combo_count: int = merges.size()
	var combo_bonus: int = maxi(0, combo_count - 1) * 4
	var score_delta: int = raw_points + combo_bonus
	score += score_delta

	var r := rng if rng != null else _default_rng()
	var spawn := spawn_random_tile(r)
	_recompute_best_tier()

	var milestone_tier: int = 0
	if best_tile_tier > prev_best_tier and (best_tile_tier == 6 or best_tile_tier == MAX_TIER):
		milestone_tier = best_tile_tier

	return {
		"changed": true,
		"slides": slides,
		"merges": merges,
		"spawn": spawn,
		"score_delta": score_delta,
		"combo_count": combo_count,
		"max_merged_tier": max_merged_tier,
		"milestone_tier": milestone_tier,
		"game_over": not has_legal_moves(),
	}


func has_legal_moves() -> bool:
	for y in range(GRID_SIZE):
		for x in range(GRID_SIZE):
			var sq: int = y * GRID_SIZE + x
			var t: int = cells[sq]
			if t == 0:
				return true
			if t < MAX_TIER:
				if x + 1 < GRID_SIZE and cells[sq + 1] == t:
					return true
				if y + 1 < GRID_SIZE and cells[sq + GRID_SIZE] == t:
					return true
	return false


func serialize() -> Dictionary:
	var arr: Array[int] = []
	for sq in range(CELL_COUNT):
		arr.append(cells[sq])
	return {
		"cells": arr,
		"score": score,
		"best_tile_tier": best_tile_tier,
		"move_count": move_count,
	}


static func deserialize(data: Dictionary) -> ChessMergeBoard:
	var b := ChessMergeBoard.new()
	var arr: Variant = data.get("cells", [])
	if arr is Array and arr.size() == CELL_COUNT:
		for sq in range(CELL_COUNT):
			b.cells[sq] = clampi(int(arr[sq]), 0, MAX_TIER)
	b.score = maxi(0, int(data.get("score", 0)))
	b.best_tile_tier = clampi(int(data.get("best_tile_tier", 1)), 1, MAX_TIER)
	b.move_count = maxi(0, int(data.get("move_count", 0)))
	b._recompute_best_tier()
	return b


func _recompute_best_tier() -> void:
	for sq in range(CELL_COUNT):
		if cells[sq] > best_tile_tier:
			best_tile_tier = cells[sq]


static func _line_indices(dir: Vector2i, line_idx: int) -> Array[int]:
	var sqs: Array[int] = []
	for step in range(GRID_SIZE):
		var x: int = 0
		var y: int = 0
		if dir.x < 0:
			x = step
			y = line_idx
		elif dir.x > 0:
			x = GRID_SIZE - 1 - step
			y = line_idx
		elif dir.y < 0:
			x = line_idx
			y = step
		else:
			x = line_idx
			y = GRID_SIZE - 1 - step
		sqs.append(y * GRID_SIZE + x)
	return sqs


static func _default_rng() -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	return rng
