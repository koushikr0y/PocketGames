extends Node

## Autoload singleton managing persistent progression and settings in user://progression.json.

const SAVE_PATH: String = "user://progression.json"
const SAVE_TMP_PATH: String = "user://progression.tmp"
const CLOUD_SLOT_NAME: String = "pocket_king_save_v1"
const CLOUD_AUTO_UPLOAD_COOLDOWN_MS: int = 15000

signal progression_changed
signal cloud_status_changed(signed_in: bool, player_name: String, status_text: String)

var _pgs_sign_in_client: Node
var _pgs_players_client: Node
var _pgs_snapshots_client: Node
var _cloud_available: bool = false
var _cloud_signed_in: bool = false
var _cloud_player_name: String = ""
var _cloud_status_text: String = "Offline"
var _cloud_busy: bool = false
var _last_cloud_upload_ms: int = -CLOUD_AUTO_UPLOAD_COOLDOWN_MS
var _manual_restore_requested: bool = false
var _pending_cloud_upload: bool = false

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
	call_deferred("_init_play_games")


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

	apply_progression_dict(parsed, false)


func apply_progression_dict(data: Dictionary, persist_local: bool = true) -> void:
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

	if persist_local:
		save_progress()


func serialize_progression_dict() -> Dictionary:
	var comp_list: Array[int] = []
	for k in completed_levels.keys():
		comp_list.append(int(k))
	comp_list.sort()

	var kt_comp_list: Array[int] = _sorted_int_keys(knights_tour_completed_levels)
	var mc_comp_list: Array[int] = _sorted_int_keys(morph_chain_completed_levels)

	return {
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


func save_progress() -> void:
	var payload: Dictionary = serialize_progression_dict()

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


## Deterministic monotonic high-watermark union merge preserving existing local unlocks & cloud unlocks.
static func merge_progression_dicts(local_data: Dictionary, cloud_data: Dictionary) -> Dictionary:
	if cloud_data.is_empty():
		return local_data.duplicate(true)
	if local_data.is_empty():
		return cloud_data.duplicate(true)

	var merged: Dictionary = local_data.duplicate(true)
	var l_hi: int = maxi(1, int(local_data.get("highest_unlocked_level", 1)))
	var c_hi: int = maxi(1, int(cloud_data.get("highest_unlocked_level", 1)))
	var hi: int = maxi(l_hi, c_hi)
	merged["highest_unlocked_level"] = hi
	merged["current_level"] = clampi(
		maxi(int(local_data.get("current_level", 1)), int(cloud_data.get("current_level", 1))),
		1,
		hi
	)
	merged["completed_levels"] = _union_int_arrays(
		local_data.get("completed_levels", []),
		cloud_data.get("completed_levels", [])
	)

	var lg_raw: Variant = local_data.get("games", {})
	var cg_raw: Variant = cloud_data.get("games", {})
	var lg: Dictionary = lg_raw if (lg_raw is Dictionary) else {}
	var cg: Dictionary = cg_raw if (cg_raw is Dictionary) else {}

	var l_cm: Dictionary = lg.get("chess_merge", {}) if (lg.get("chess_merge", {}) is Dictionary) else {}
	var c_cm: Dictionary = cg.get("chess_merge", {}) if (cg.get("chess_merge", {}) is Dictionary) else {}
	var l_cm_run: Variant = l_cm.get("active_run", {})
	var c_cm_run: Variant = c_cm.get("active_run", {})
	var cm_run: Dictionary = l_cm_run.duplicate(true) if (l_cm_run is Dictionary and not l_cm_run.is_empty()) else (c_cm_run.duplicate(true) if (c_cm_run is Dictionary) else {})

	var l_kt: Dictionary = lg.get("knights_tour", {}) if (lg.get("knights_tour", {}) is Dictionary) else {}
	var c_kt: Dictionary = cg.get("knights_tour", {}) if (cg.get("knights_tour", {}) is Dictionary) else {}
	var kt_hi: int = maxi(maxi(1, int(l_kt.get("highest_unlocked_level", 1))), maxi(1, int(c_kt.get("highest_unlocked_level", 1))))

	var l_mc: Dictionary = lg.get("morph_chain", {}) if (lg.get("morph_chain", {}) is Dictionary) else {}
	var c_mc: Dictionary = cg.get("morph_chain", {}) if (cg.get("morph_chain", {}) is Dictionary) else {}
	var mc_hi: int = maxi(maxi(1, int(l_mc.get("highest_unlocked_level", 1))), maxi(1, int(c_mc.get("highest_unlocked_level", 1))))

	var l_ks: Dictionary = lg.get("kings_stand", {}) if (lg.get("kings_stand", {}) is Dictionary) else {}
	var c_ks: Dictionary = cg.get("kings_stand", {}) if (cg.get("kings_stand", {}) is Dictionary) else {}
	var l_ks_run: Variant = l_ks.get("active_run", {})
	var c_ks_run: Variant = c_ks.get("active_run", {})
	var ks_run: Dictionary = l_ks_run.duplicate(true) if (l_ks_run is Dictionary and not l_ks_run.is_empty()) else (c_ks_run.duplicate(true) if (c_ks_run is Dictionary) else {})

	var l_ar: Dictionary = lg.get("arena", {}) if (lg.get("arena", {}) is Dictionary) else {}
	var c_ar: Dictionary = cg.get("arena", {}) if (cg.get("arena", {}) is Dictionary) else {}
	var l_games: int = int(l_ar.get("wins", 0)) + int(l_ar.get("losses", 0)) + int(l_ar.get("draws", 0))
	var c_games: int = int(c_ar.get("wins", 0)) + int(c_ar.get("losses", 0)) + int(c_ar.get("draws", 0))
	var best_ar: Dictionary = l_ar if (l_games > c_games or (l_games == c_games and int(l_ar.get("skill", 1000)) >= int(c_ar.get("skill", 1000)))) else c_ar

	merged["games"] = {
		"chess_merge": {
			"best_score": maxi(int(l_cm.get("best_score", 0)), int(c_cm.get("best_score", 0))),
			"best_tier": clampi(maxi(int(l_cm.get("best_tier", 1)), int(c_cm.get("best_tier", 1))), 1, 11),
			"active_run": cm_run,
		},
		"knights_tour": {
			"highest_unlocked_level": kt_hi,
			"current_level": clampi(maxi(int(l_kt.get("current_level", 1)), int(c_kt.get("current_level", 1))), 1, kt_hi),
			"completed_levels": _union_int_arrays(l_kt.get("completed_levels", []), c_kt.get("completed_levels", [])),
		},
		"morph_chain": {
			"highest_unlocked_level": mc_hi,
			"current_level": clampi(maxi(int(l_mc.get("current_level", 1)), int(c_mc.get("current_level", 1))), 1, mc_hi),
			"completed_levels": _union_int_arrays(l_mc.get("completed_levels", []), c_mc.get("completed_levels", [])),
		},
		"kings_stand": {
			"best_score": maxi(int(l_ks.get("best_score", 0)), int(c_ks.get("best_score", 0))),
			"best_wave": maxi(1, maxi(int(l_ks.get("best_wave", 1)), int(c_ks.get("best_wave", 1)))),
			"active_run": ks_run,
		},
		"arena": {
			"skill": clampi(int(best_ar.get("skill", best_ar.get("rating", 1000))), 400, 3200),
			"wins": maxi(0, int(best_ar.get("wins", 0))),
			"losses": maxi(0, int(best_ar.get("losses", 0))),
			"draws": maxi(0, int(best_ar.get("draws", 0))),
		},
	}
	return merged


static func _union_int_arrays(a_raw: Variant, b_raw: Variant) -> Array[int]:
	var seen: Dictionary = {}
	if a_raw is Array:
		for v in a_raw:
			seen[int(v)] = true
	if b_raw is Array:
		for v in b_raw:
			seen[int(v)] = true
	var out: Array[int] = []
	for k in seen.keys():
		out.append(int(k))
	out.sort()
	return out


func mark_level_completed(level_num: int) -> void:
	completed_levels[str(level_num)] = true
	if level_num >= highest_unlocked_level:
		highest_unlocked_level = level_num + 1
	current_level = level_num + 1
	save_progress()
	progression_changed.emit()
	_schedule_cloud_upload()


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
	var new_best := score > chess_merge_best_score or best_tier > chess_merge_best_tier
	if score > chess_merge_best_score:
		chess_merge_best_score = score
	if best_tier > chess_merge_best_tier:
		chess_merge_best_tier = best_tier
	chess_merge_active_run = serialized_board.duplicate(true)
	save_progress()
	progression_changed.emit()
	if new_best:
		_schedule_cloud_upload()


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
	_schedule_cloud_upload()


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
	_schedule_cloud_upload()


func set_morph_chain_level(level_num: int) -> void:
	morph_chain_current_level = clampi(level_num, 1, morph_chain_highest_level)
	save_progress()
	progression_changed.emit()


func update_kings_stand_run(score: int, wave_num: int, serialized_board: Dictionary) -> void:
	var new_best := score > kings_stand_best_score or wave_num > kings_stand_best_wave
	if score > kings_stand_best_score:
		kings_stand_best_score = score
	if wave_num > kings_stand_best_wave:
		kings_stand_best_wave = wave_num
	kings_stand_active_run = serialized_board.duplicate(true)
	save_progress()
	progression_changed.emit()
	if new_best:
		_schedule_cloud_upload()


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
	_schedule_cloud_upload()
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


func _init_play_games() -> void:
	var pg := get_node_or_null("/root/GodotPlayGameServices")
	if pg == null or not pg.has_method("initialize"):
		return
	if OS.get_name() != "Android":
		_cloud_status_text = "Available on Android Play Store builds"
		cloud_status_changed.emit(false, "", _cloud_status_text)
		return

	pg.call("initialize")
	if pg.get("android_plugin") == null:
		_cloud_status_text = "Play Games unavailable"
		cloud_status_changed.emit(false, "", _cloud_status_text)
		return

	_cloud_available = true
	var sign_in_cls: Variant = load("res://addons/GodotPlayGameServices/scripts/sign_in/sign_in_client.gd")
	var players_cls: Variant = load("res://addons/GodotPlayGameServices/scripts/players/players_client.gd")
	var snapshots_cls: Variant = load("res://addons/GodotPlayGameServices/scripts/snapshots/snapshots_client.gd")
	if sign_in_cls == null or players_cls == null or snapshots_cls == null:
		_cloud_available = false
		_cloud_status_text = "Play Games scripts unavailable"
		cloud_status_changed.emit(false, "", _cloud_status_text)
		return

	_pgs_sign_in_client = sign_in_cls.new()
	_pgs_players_client = players_cls.new()
	_pgs_snapshots_client = snapshots_cls.new()
	add_child(_pgs_sign_in_client)
	add_child(_pgs_players_client)
	add_child(_pgs_snapshots_client)

	_pgs_sign_in_client.connect("user_authenticated", _on_pgs_user_authenticated)
	_pgs_players_client.connect("current_player_loaded", _on_pgs_current_player_loaded)
	_pgs_snapshots_client.connect("game_loaded", _on_pgs_game_loaded)
	_pgs_snapshots_client.connect("game_saved", _on_pgs_game_saved)
	_pgs_snapshots_client.connect("conflict_emitted", _on_pgs_conflict_emitted)

	_cloud_status_text = "Signing in automatically..."
	cloud_status_changed.emit(false, "", _cloud_status_text)
	_pgs_sign_in_client.call("is_authenticated")


func _on_pgs_user_authenticated(is_auth: bool) -> void:
	_cloud_signed_in = is_auth
	if is_auth:
		_cloud_busy = true
		_cloud_status_text = "Syncing cloud save..."
		cloud_status_changed.emit(true, _cloud_player_name, _cloud_status_text)
		_pgs_players_client.call("load_current_player", false)
		_pgs_snapshots_client.call("load_game", CLOUD_SLOT_NAME, false)
	else:
		_cloud_busy = false
		_cloud_player_name = ""
		_cloud_status_text = "Not signed in • Playing offline"
		cloud_status_changed.emit(false, "", _cloud_status_text)


func _on_pgs_current_player_loaded(player: Variant) -> void:
	if player != null:
		var pname: String = str(player.get("display_name")) if player.get("display_name") != null else ""
		if not pname.is_empty():
			_cloud_player_name = pname
			cloud_status_changed.emit(_cloud_signed_in, _cloud_player_name, _cloud_status_text)


func _on_pgs_game_loaded(snapshot: Variant) -> void:
	_cloud_busy = false
	var was_manual := _manual_restore_requested
	_manual_restore_requested = false

	var snap_bytes: PackedByteArray = PackedByteArray()
	if snapshot != null and snapshot.get("content") is PackedByteArray:
		snap_bytes = snapshot.get("content")
	if snapshot == null or snap_bytes.is_empty():
		_cloud_status_text = "Backing up local progress..."
		cloud_status_changed.emit(_cloud_signed_in, _cloud_player_name, _cloud_status_text)
		cloud_save_now()
		return

	var json_str: String = snap_bytes.get_string_from_utf8()
	var parsed: Variant = JSON.parse_string(json_str)
	if not (parsed is Dictionary):
		_cloud_status_text = "Cloud sync error"
		cloud_status_changed.emit(_cloud_signed_in, _cloud_player_name, _cloud_status_text)
		return

	var local_dict := serialize_progression_dict()
	var cloud_dict: Dictionary = parsed
	var merged := merge_progression_dicts(local_dict, cloud_dict)

	if JSON.stringify(merged) != JSON.stringify(local_dict):
		apply_progression_dict(merged, true)
		progression_changed.emit()

	if JSON.stringify(merged) != JSON.stringify(cloud_dict):
		cloud_save_now()
	elif _pending_cloud_upload:
		_pending_cloud_upload = false
		cloud_save_now()
	else:
		_cloud_status_text = "Cloud progress up to date" if was_manual else "Synced with Play Games"
		cloud_status_changed.emit(_cloud_signed_in, _cloud_player_name, _cloud_status_text)


func _on_pgs_conflict_emitted(conflict: Variant) -> void:
	if conflict == null:
		return
	var merged := serialize_progression_dict()
	for snap in [conflict.get("conflicting_snapshot"), conflict.get("server_snapshot")]:
		if snap != null and snap.get("content") is PackedByteArray:
			var s_bytes: PackedByteArray = snap.get("content")
			if not s_bytes.is_empty():
				var p: Variant = JSON.parse_string(s_bytes.get_string_from_utf8())
				if p is Dictionary:
					merged = merge_progression_dicts(merged, p)
	apply_progression_dict(merged, true)
	progression_changed.emit()
	cloud_save_now()


func _on_pgs_game_saved(is_saved: bool, _save_name: String, _desc: String) -> void:
	_cloud_busy = false
	if is_saved:
		_last_cloud_upload_ms = Time.get_ticks_msec()
		_pending_cloud_upload = false
		_cloud_status_text = "Saved to Play Games Cloud"
	else:
		_cloud_status_text = "Cloud save retry pending"
	cloud_status_changed.emit(_cloud_signed_in, _cloud_player_name, _cloud_status_text)


func _schedule_cloud_upload() -> void:
	if not _cloud_available or not _cloud_signed_in:
		return
	if _cloud_busy:
		_pending_cloud_upload = true
		return
	var now_ms := Time.get_ticks_msec()
	if now_ms - _last_cloud_upload_ms < CLOUD_AUTO_UPLOAD_COOLDOWN_MS:
		_pending_cloud_upload = true
		return
	cloud_save_now()


func cloud_sign_in() -> void:
	if not _cloud_available or _pgs_sign_in_client == null:
		_cloud_status_text = "Available on Google Play Android builds"
		cloud_status_changed.emit(false, "", _cloud_status_text)
		return
	_cloud_busy = true
	_cloud_status_text = "Signing in..."
	cloud_status_changed.emit(_cloud_signed_in, _cloud_player_name, _cloud_status_text)
	_pgs_sign_in_client.call("sign_in")


func cloud_save_now() -> void:
	if not _cloud_available or not _cloud_signed_in or _pgs_snapshots_client == null:
		return
	_cloud_busy = true
	_cloud_status_text = "Saving to cloud..."
	cloud_status_changed.emit(_cloud_signed_in, _cloud_player_name, _cloud_status_text)
	var data_bytes := JSON.stringify(serialize_progression_dict()).to_utf8_buffer()
	var desc := "Royal Mate Lv %d • Morph Lv %d • Merge %d" % [
		highest_unlocked_level,
		morph_chain_highest_level,
		chess_merge_best_score,
	]
	_pgs_snapshots_client.call("save_game", CLOUD_SLOT_NAME, desc, data_bytes, 0, highest_unlocked_level)


func cloud_restore_now() -> void:
	if not _cloud_available or not _cloud_signed_in or _pgs_snapshots_client == null:
		return
	_cloud_busy = true
	_manual_restore_requested = true
	_cloud_status_text = "Checking cloud save..."
	cloud_status_changed.emit(_cloud_signed_in, _cloud_player_name, _cloud_status_text)
	_pgs_snapshots_client.call("load_game", CLOUD_SLOT_NAME, false)


func get_cloud_summary() -> Dictionary:
	return {
		"available": _cloud_available,
		"android": OS.get_name() == "Android",
		"signed_in": _cloud_signed_in,
		"player_name": _cloud_player_name,
		"status_text": _cloud_status_text,
		"busy": _cloud_busy,
	}
