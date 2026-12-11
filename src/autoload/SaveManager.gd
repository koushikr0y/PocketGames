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
var last_menu_theme_idx: int = -1
var _session_menu_theme_idx: int = -1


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
	last_menu_theme_idx = int(data.get("last_menu_theme_idx", -1))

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

	var payload: Dictionary = {
		"version": 1,
		"highest_unlocked_level": highest_unlocked_level,
		"current_level": current_level,
		"completed_levels": comp_list,
		"show_legal_dots": show_legal_dots,
		"sound_enabled": sound_enabled,
		"last_menu_theme_idx": last_menu_theme_idx,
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
