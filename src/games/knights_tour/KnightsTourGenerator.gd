@warning_ignore("integer_division")
class_name KnightsTourGenerator
extends RefCounted

## Deterministic cutout Knight's Tour generator.
## Ramps grid complexity: 3x4/4x4 (Levels 1-4) -> 5x5 cutouts (Levels 5-12) -> 6x6 cutouts (Levels 13+).

# Curated Level 1-4 cutout layouts (w, h, empty_cells_to_remove, start_sq)
const STARTER_LAYOUTS: Array = [
	# Level 1 (4x3 = 12 tiles, complete clean L-jump tour): start at (0,0)
	{ "w": 4, "h": 3, "cuts": [], "start": Vector2i(0, 0) },
	# Level 2 (4x4 with 3 cutouts -> 13 tiles)
	{ "w": 4, "h": 4, "cuts": [Vector2i(3, 0), Vector2i(0, 3), Vector2i(3, 3)], "start": Vector2i(0, 0) },
	# Level 3 (5x4 with 4 cutouts -> 16 tiles, notched diamond)
	{ "w": 5, "h": 4, "cuts": [Vector2i(0, 0), Vector2i(4, 0), Vector2i(0, 3), Vector2i(4, 3)], "start": Vector2i(1, 0) },
	# Level 4 (5x5 with 4 corners cut -> 21 tiles)
	{ "w": 5, "h": 5, "cuts": [Vector2i(0, 0), Vector2i(4, 0), Vector2i(0, 4), Vector2i(4, 4)], "start": Vector2i(1, 0) },
]


static func generate_level(level_num: int) -> Dictionary:
	var lv: int = maxi(1, level_num)

	if lv <= STARTER_LAYOUTS.size():
		var spec: Dictionary = STARTER_LAYOUTS[lv - 1]
		var w_s: int = int(spec.w)
		var h_s: int = int(spec.h)
		var mask_s: int = _mask_from_cuts(w_s, h_s, spec.cuts)
		var st_v: Vector2i = spec.start
		var start_s: int = st_v.y * w_s + st_v.x
		var b_s := KnightsTourBoard.new()
		b_s.setup(w_s, h_s, mask_s, start_s)
		var res_s := KnightsTourSolver.solve_from_state(b_s, 35000)
		if bool(res_s.get("solvable", false)):
			var sol_s: Array[int] = [start_s]
			for v in res_s.remaining_path:
				sol_s.append(int(v))
			b_s.solution_path = sol_s
			return { "level": lv, "board": b_s, "w": w_s, "h": h_s }

	var w: int = 5
	var h: int = 5
	var cut_min: int = 3
	var cut_max: int = 6
	if lv >= 13:
		w = 6
		h = 6
		cut_min = 4
		cut_max = 9
	elif lv <= 4:
		w = 4
		h = 4
		cut_min = 2
		cut_max = 4

	var rng := RandomNumberGenerator.new()
	rng.seed = hash("PocketKing_KnightsTour_v1_%d" % lv)

	for _attempt in range(140):
		var cut_count: int = rng.randi_range(cut_min, cut_max)
		var cuts: Array = _pick_aesthetic_cuts(w, h, cut_count, rng)
		var mask: int = _mask_from_cuts(w, h, cuts)

		# Collect active squares and pick a valid starting square
		var active: Array[int] = []
		for sq in range(w * h):
			if ((mask >> sq) & 1) != 0:
				active.append(sq)
		if active.size() < 10:
			continue

		# Try up to 4 candidate start squares on this cutout board
		for _s_try in range(4):
			var start_sq: int = active[rng.randi_range(0, active.size() - 1)]
			var b := KnightsTourBoard.new()
			b.setup(w, h, mask, start_sq)
			var res := KnightsTourSolver.solve_from_state(b, 20000)
			if bool(res.get("solvable", false)):
				var sol_p: Array[int] = [start_sq]
				for v in res.remaining_path:
					sol_p.append(int(v))
				b.solution_path = sol_p
				return { "level": lv, "board": b, "w": w, "h": h }

	# Guaranteed solvable fallback (full 5x5 or 6x6 from (0,0) always solves cleanly)
	var fb_mask: int = (1 << (w * h)) - 1
	var b_fb := KnightsTourBoard.new()
	b_fb.setup(w, h, fb_mask, 0)
	var res_fb := KnightsTourSolver.solve_from_state(b_fb, 35000)
	if bool(res_fb.get("solvable", false)):
		var sol_fb: Array[int] = [0]
		for v in res_fb.remaining_path:
			sol_fb.append(int(v))
		b_fb.solution_path = sol_fb
	return { "level": lv, "board": b_fb, "w": w, "h": h }


static func _mask_from_cuts(w: int, h: int, cuts: Array) -> int:
	var mask: int = (1 << (w * h)) - 1
	for c in cuts:
		var v: Vector2i = c
		if v.x >= 0 and v.x < w and v.y >= 0 and v.y < h:
			mask &= ~(1 << (v.y * w + v.x))
	return mask


static func _pick_aesthetic_cuts(w: int, h: int, target_cuts: int, rng: RandomNumberGenerator) -> Array:
	var cut_set: Dictionary = {}
	var candidates: Array[Vector2i] = []
	for y in range(h):
		for x in range(w):
			# Prefer cutting corners and perimeter notches for clean silhouette shapes
			var is_edge: bool = (x == 0 or x == w - 1 or y == 0 or y == h - 1)
			if is_edge or rng.randf() < 0.25:
				candidates.append(Vector2i(x, y))

	for i in range(candidates.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var tmp := candidates[i]
		candidates[i] = candidates[j]
		candidates[j] = tmp

	for c in candidates:
		if cut_set.size() >= target_cuts:
			break
		cut_set[c] = true
		# Optionally mirror symmetrically for pleasing balanced boards
		if cut_set.size() < target_cuts and rng.randf() < 0.50:
			var sym := Vector2i(w - 1 - c.x, h - 1 - c.y)
			cut_set[sym] = true

	var out: Array = []
	for k in cut_set.keys():
		out.append(k)
	return out
