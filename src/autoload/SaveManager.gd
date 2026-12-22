extends Node

## Autoload singleton managing persistent progression and settings in user://progression.json.

const SAVE_PATH: String = "user://progression.json"
const SAVE_TMP_PATH: String = "user://progression.tmp"

signal progression_changed

var highest_unlocked_level: int = 1
var current_level: int = 1
var completed_levels: Dictionary = {} # { "1": true, ... }
var show_legal_dots: bool = true
var sound_enabled: bool = true
var haptics_enabled: bool = true
var last_menu_theme_idx: int = -1
var _session_menu_theme_idx: int = -1

var chess_merge_best_score: int = 0
var chess_merge_best_tier: int = 1
var chess_merge_active_run: Dictionary = {}

var knights_tour_highest_level: int = 1
var knights_tour_current_level: int = 1
var knights_tour_completed_levels: Dictionary = {}

var morph_chain_highest_level: int = 1
var morph_chain_current_level: int = 1
var morph_chain_completed_levels: Dictionary = {}

var kings_stand_best_score: int = 0
var kings_stand_best_wave: int = 1
var kings_stand_active_run: Dictionary = {}

var arena_skill: int = 1000
var arena_wins: int = 0
var arena_losses: int = 0
var arena_draws: int = 0
var arena_pending_match: Dictionary = {}

var _session_play_update_checked: bool = false


func _ready() -> void:
	load_progress()


func load_progress() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		save_progress()
		return

	var file := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if file == null:
		return
	var text := file.get_as_text()
	file.close()

	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		return

	var data: Dictionary = parsed
	highest_unlocked_level = maxi(1, int(data.get("highest_unlocked_level", 1)))
	current_level = clampi(int(data.get("current_level", 1)), 1, highest_unlocked_level)
	show_legal_dots = bool(data.get("show_legal_dots", true))
	sound_enabled = bool(data.get("sound_enabled", true))
	haptics_enabled = bool(data.get("haptics_enabled", true))
	last_menu_theme_idx = int(data.get("last_menu_theme_idx", -1))

	var games_raw: Variant = data.get("games", {})
	if games_raw is Dictionary:
		var cm_raw: Variant = games_raw.get("chess_merge", {})
		if cm_raw is Dictionary:
			chess_merge_best_score = maxi(0, int(cm_raw.get("best_score", 0)))
			chess_merge_best_tier = clampi(int(cm_raw.get("best_tier", 1)), 1, 11)
			var run_raw: Variant = cm_raw.get("active_run", {})
			chess_merge_active_run = run_raw.duplicate(true) if (run_raw is Dictionary) else {}

		var kt_raw: Variant = games_raw.get("knights_tour", {})
		if kt_raw is Dictionary:
			knights_tour_highest_level = maxi(1, int(kt_raw.get("highest_unlocked_level", 1)))
			knights_tour_current_level = clampi(int(kt_raw.get("current_level", 1)), 1, knights_tour_highest_level)
			knights_tour_completed_levels.clear()
			var kt_comp: Variant = kt_raw.get("completed_levels", [])
			if kt_comp is Array:
				for lv in kt_comp:
					knights_tour_completed_levels[str(int(lv))] = true

		var mc_raw: Variant = games_raw.get("morph_chain", {})
		if mc_raw is Dictionary:
			morph_chain_highest_level = maxi(1, int(mc_raw.get("highest_unlocked_level", 1)))
			morph_chain_current_level = clampi(int(mc_raw.get("current_level", 1)), 1, morph_chain_highest_level)
			morph_chain_completed_levels.clear()
			var mc_comp: Variant = mc_raw.get("completed_levels", [])
			if mc_comp is Array:
				for lv in mc_comp:
					morph_chain_completed_levels[str(int(lv))] = true

		var ks_raw: Variant = games_raw.get("kings_stand", {})
		if ks_raw is Dictionary:
			kings_stand_best_score = maxi(0, int(ks_raw.get("best_score", 0)))
			kings_stand_best_wave = maxi(1, int(ks_raw.get("best_wave", 1)))
			var ks_run: Variant = ks_raw.get("active_run", {})
			kings_stand_active_run = ks_run.duplicate(true) if (ks_run is Dictionary) else {}

		var ar_raw: Variant = games_raw.get("arena", {})
		if ar_raw is Dictionary:
			arena_skill = clampi(int(ar_raw.get("skill", ar_raw.get("rating", 1000))), 400, 3200)
			arena_wins = maxi(0, int(ar_raw.get("wins", 0)))
			arena_losses = maxi(0, int(ar_raw.get("losses", 0)))
			arena_draws = maxi(0, int(ar_raw.get("draws", 0)))

	completed_levels.clear()
	var comp_arr: Variant = data.get("completed_levels", [])
	if comp_arr is Array:
		for lv in comp_arr:
			completed_levels[str(int(lv))] = true


func save_progress() -> void:
	var comp_list: Array[int] = []
	for k in completed_levels.keys():
		comp_list.append(int(k))
	comp_list.sort()

	var kt_comp_list: Array[int] = _sorted_int_keys(knights_tour_completed_levels)
	var mc_comp_list: Array[int] = _sorted_int_keys(morph_chain_completed_levels)

	var payload: Dictionary = {
		"version": 2,
		"highest_unlocked_level": highest_unlocked_level,
		"current_level": current_level,
		"completed_levels": comp_list,
		"show_legal_dots": show_legal_dots,
		"sound_enabled": sound_enabled,
		"haptics_enabled": haptics_enabled,
		"last_menu_theme_idx": last_menu_theme_idx,
		"games": {
			"chess_merge": {
				"best_score": chess_merge_best_score,
				"best_tier": chess_merge_best_tier,
				"active_run": chess_merge_active_run,
			},
			"knights_tour": {
				"highest_unlocked_level": knights_tour_highest_level,
				"current_level": knights_tour_current_level,
				"completed_levels": kt_comp_list,
			},
			"morph_chain": {
				"highest_unlocked_level": morph_chain_highest_level,
				"current_level": morph_chain_current_level,
				"completed_levels": mc_comp_list,
			},
			"kings_stand": {
				"best_score": kings_stand_best_score,
				"best_wave": kings_stand_best_wave,
				"active_run": kings_stand_active_run,
			},
			"arena": {
				"skill": arena_skill,
				"wins": arena_wins,
				"losses": arena_losses,
				"draws": arena_draws,
			},
		},
	}

	var file := FileAccess.open(SAVE_TMP_PATH, FileAccess.WRITE)
	if file == null:
		return
	file.store_string(JSON.stringify(payload))
	file.close()

	# Atomic swap on supported platforms; fallback direct write if rename fails
	var abs_tmp := ProjectSettings.globalize_path(SAVE_TMP_PATH)
	var abs_dst := ProjectSettings.globalize_path(SAVE_PATH)
	if DirAccess.rename_absolute(abs_tmp, abs_dst) != OK:
		var direct := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
		if direct != null:
			direct.store_string(JSON.stringify(payload))
			direct.close()


func mark_level_completed(level_num: int) -> void:
	completed_levels[str(level_num)] = true
	if level_num >= highest_unlocked_level:
		highest_unlocked_level = level_num + 1
	current_level = level_num + 1
	save_progress()
	progression_changed.emit()


func set_current_level(level_num: int) -> void:
	current_level = clampi(level_num, 1, highest_unlocked_level)
	save_progress()
	progression_changed.emit()


func is_level_completed(level_num: int) -> bool:
	return completed_levels.has(str(level_num))


func is_level_unlocked(level_num: int) -> bool:
	return level_num >= 1 and level_num <= highest_unlocked_level


const MENU_THEME_INDICES: Array[int] = [0, 1, 2, 3, 5, 6]


func get_session_menu_theme_index() -> int:
	var pool: Array[int] = MENU_THEME_INDICES
	if pool.is_empty():
		return 0
	if _session_menu_theme_idx == -1 or not pool.has(_session_menu_theme_idx):
		var candidates: Array[int] = []
		for idx in pool:
			if idx != last_menu_theme_idx:
				candidates.append(idx)
		if candidates.is_empty():
			candidates = pool
		var rng := RandomNumberGenerator.new()
		rng.randomize()
		_session_menu_theme_idx = candidates[rng.randi_range(0, candidates.size() - 1)]
		last_menu_theme_idx = _session_menu_theme_idx
		save_progress()
	return _session_menu_theme_idx


func update_chess_merge_run(score: int, best_tier: int, serialized_board: Dictionary) -> void:
	if score > chess_merge_best_score:
		chess_merge_best_score = score
	if best_tier > chess_merge_best_tier:
		chess_merge_best_tier = best_tier
	chess_merge_active_run = serialized_board.duplicate(true)
	save_progress()
	progression_changed.emit()


func clear_chess_merge_run() -> void:
	chess_merge_active_run = {}
	save_progress()
	progression_changed.emit()


func mark_knights_tour_completed(level_num: int) -> void:
	knights_tour_completed_levels[str(level_num)] = true
	if level_num >= knights_tour_highest_level:
		knights_tour_highest_level = level_num + 1
	knights_tour_current_level = level_num + 1
	save_progress()
	progression_changed.emit()


func set_knights_tour_level(level_num: int) -> void:
	knights_tour_current_level = clampi(level_num, 1, knights_tour_highest_level)
	save_progress()
	progression_changed.emit()


func mark_morph_chain_completed(level_num: int) -> void:
	morph_chain_completed_levels[str(level_num)] = true
	if level_num >= morph_chain_highest_level:
		morph_chain_highest_level = level_num + 1
	morph_chain_current_level = level_num + 1
	save_progress()
	progression_changed.emit()


func set_morph_chain_level(level_num: int) -> void:
	morph_chain_current_level = clampi(level_num, 1, morph_chain_highest_level)
	save_progress()
	progression_changed.emit()


func update_kings_stand_run(score: int, wave_num: int, serialized_board: Dictionary) -> void:
	if score > kings_stand_best_score:
		kings_stand_best_score = score
	if wave_num > kings_stand_best_wave:
		kings_stand_best_wave = wave_num
	kings_stand_active_run = serialized_board.duplicate(true)
	save_progress()
	progression_changed.emit()


func clear_kings_stand_run() -> void:
	kings_stand_active_run = {}
	save_progress()
	progression_changed.emit()


func set_arena_pending_match(match_cfg: Dictionary) -> void:
	arena_pending_match = match_cfg.duplicate(true)


func record_arena_result(result: String, opponent_skill: int) -> int:
	## result: "win" | "loss" | "draw". Quietly calibrates internal matchmaking skill.
	var actual: float = 0.5
	if result == "win":
		actual = 1.0
		arena_wins += 1
	elif result == "loss":
		actual = 0.0
		arena_losses += 1
	else:
		arena_draws += 1

	var expected: float = 1.0 / (1.0 + pow(10.0, float(opponent_skill - arena_skill) / 400.0))
	var delta: int = int(round(32.0 * (actual - expected)))
	if result == "win":
		delta = maxi(6, delta)
	elif result == "loss":
		delta = mini(-5, delta)
	var old_skill: int = arena_skill
	arena_skill = clampi(arena_skill + delta, 400, 3200)
	save_progress()
	progression_changed.emit()
	return arena_skill - old_skill


func _sorted_int_keys(dict_map: Dictionary) -> Array[int]:
	var out: Array[int] = []
	for k in dict_map.keys():
		out.append(int(k))
	out.sort()
	return out


func check_play_store_updates_once() -> void:
	if _session_play_update_checked:
		return
	_session_play_update_checked = true
	if not Engine.has_singleton("PlayUpdatePlugin"):
		return
	var plugin := Engine.get_singleton("PlayUpdatePlugin")
	if plugin == null:
		return
	if plugin.has_signal("flexible_update_downloaded") and not plugin.is_connected("flexible_update_downloaded", _on_flexible_update_downloaded):
		plugin.connect("flexible_update_downloaded", _on_flexible_update_downloaded)
	if plugin.has_method("checkForUpdates"):
		plugin.call("checkForUpdates", true)


func _on_flexible_update_downloaded() -> void:
	if Engine.has_singleton("PlayUpdatePlugin"):
		var plugin := Engine.get_singleton("PlayUpdatePlugin")
		if plugin != null and plugin.has_method("completeFlexibleUpdate"):
			plugin.call("completeFlexibleUpdate")
