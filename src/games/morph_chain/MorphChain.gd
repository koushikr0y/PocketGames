extends Control

## Morph Chain (Transform-on-Capture Puzzle) scene controller:
## Deep Indigo felt backdrop, 2-row mobile HUD, endless seeded levels generated in
## WorkerThreadPool, 2-stage HintArrow solver hints, Undo, and dead-end recovery.

const FONT_BLACK_PATH := "res://assets/fonts/Outfit-Black.ttf"
const FONT_BOLD_PATH := "res://assets/fonts/Outfit-Bold.ttf"
const FONT_MED_PATH := "res://assets/fonts/Outfit-Medium.ttf"

var _font_black: Font
var _font_bold: Font
var _font_medium: Font

var _bg: ColorRect
var _bg_mat: ShaderMaterial
var _bg_gray_tween: Tween
var _root_margin: MarginContainer

var _level_lbl: Label
var _targets_pill_lbl: Label
var _form_pill_lbl: Label
var _victory_banner: Label
var _loading_lbl: Label

var _board_view: MorphChainBoardView
var _hint_btn: CircleIconButton
var _undo_btn: CircleIconButton
var _undo_pulse_tween: Tween
var _sound_btn: CircleIconButton
var _help_popup: HowToPlayPopup
var _sfx: SoundFX

var _active_level: int = 1
var _initial_board: MorphChainBoard = null
var _board: MorphChainBoard = null
var _level_finished: bool = false
var _dead_end: bool = false
var _hint_stage: int = 0
var _cached_hint: Dictionary = {}

var _level_cache: Dictionary = {}
var _in_flight: Dictionary = {}
var _cache_mutex: Mutex = Mutex.new()


func _ready() -> void:
	_init_fonts()
	_build_ui()
	resized.connect(_apply_safe_area_margins)
	call_deferred("_apply_safe_area_margins")
	_load_level(SaveManager.morph_chain_current_level)


func _exit_tree() -> void:
	_cache_mutex.lock()
	var tasks := _in_flight.values()
	_in_flight.clear()
	_cache_mutex.unlock()
	for tid in tasks:
		WorkerThreadPool.wait_for_task_completion(int(tid))


func _init_fonts() -> void:
	if ResourceLoader.exists(FONT_BLACK_PATH):
		_font_black = load(FONT_BLACK_PATH)
	if ResourceLoader.exists(FONT_BOLD_PATH):
		_font_bold = load(FONT_BOLD_PATH)
	if ResourceLoader.exists(FONT_MED_PATH):
		_font_medium = load(FONT_MED_PATH)


func _apply_font(ctrl: Control, f: Font) -> void:
	if ctrl != null and f != null:
		ctrl.add_theme_font_override("font", f)


func _build_ui() -> void:
	_sfx = SoundFX.new()
	add_child(_sfx)
	_sfx.set_sound_enabled(SaveManager.sound_enabled)

	# Deep Indigo matte felt background (Morph Chain signature color)
	_bg = ColorRect.new()
	_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bg_mat = Board3DAssets.create_matte_felt_material(ChessConstants.THEME_COLORS[3])
	_bg.material = _bg_mat
	add_child(_bg)

	_root_margin = MarginContainer.new()
	_root_margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root_margin.add_theme_constant_override("margin_left", 28)
	_root_margin.add_theme_constant_override("margin_right", 28)
	_root_margin.add_theme_constant_override("margin_top", 84)
	_root_margin.add_theme_constant_override("margin_bottom", 64)
	add_child(_root_margin)

	var root_vbox := VBoxContainer.new()
	root_vbox.add_theme_constant_override("separation", 12)
	_root_margin.add_child(root_vbox)

	# --- TOP NAVIGATION BAR + FULL-WIDTH HEADER ---
	var top_bar := VBoxContainer.new()
	top_bar.add_theme_constant_override("separation", 10)
	root_vbox.add_child(top_bar)

	var nav_row := HBoxContainer.new()
	nav_row.alignment = BoxContainer.ALIGNMENT_CENTER
	top_bar.add_child(nav_row)

	var menu_btn := CircleIconButton.new()
	menu_btn.custom_minimum_size = Vector2(104, 104)
	menu_btn.icon_kind = CircleIconButton.IconKind.GRID
	menu_btn.circle_mode = false
	menu_btn.pressed.connect(_on_menu_pressed)
	nav_row.add_child(menu_btn)

	var nav_sp := Control.new()
	nav_sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nav_row.add_child(nav_sp)

	var right_tools := HBoxContainer.new()
	right_tools.add_theme_constant_override("separation", 12)
	nav_row.add_child(right_tools)

	var help_btn := CircleIconButton.new()
	help_btn.custom_minimum_size = Vector2(104, 104)
	help_btn.icon_kind = CircleIconButton.IconKind.HELP
	help_btn.circle_mode = false
	help_btn.pressed.connect(_on_help_pressed)
	right_tools.add_child(help_btn)

	var restart_btn := CircleIconButton.new()
	restart_btn.custom_minimum_size = Vector2(104, 104)
	restart_btn.icon_kind = CircleIconButton.IconKind.RESTART
	restart_btn.circle_mode = false
	restart_btn.pressed.connect(_on_restart_pressed)
	right_tools.add_child(restart_btn)

	_sound_btn = CircleIconButton.new()
	_sound_btn.custom_minimum_size = Vector2(104, 104)
	_sound_btn.icon_kind = CircleIconButton.IconKind.SOUND_ON if SaveManager.sound_enabled else CircleIconButton.IconKind.SOUND_OFF
	_sound_btn.circle_mode = false
	_sound_btn.pressed.connect(_toggle_sound)
	right_tools.add_child(_sound_btn)

	var title_box := VBoxContainer.new()
	title_box.alignment = BoxContainer.ALIGNMENT_CENTER
	title_box.add_theme_constant_override("separation", 8)
	top_bar.add_child(title_box)

	_level_lbl = Label.new()
	_level_lbl.text = "Level 1"
	_level_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_level_lbl.add_theme_font_size_override("font_size", 36)
	_level_lbl.add_theme_color_override("font_color", Color(1, 1, 1, 0.90))
	_apply_font(_level_lbl, _font_bold)
	title_box.add_child(_level_lbl)

	var game_title := Label.new()
	game_title.text = "Morph Chain"
	game_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	game_title.add_theme_font_size_override("font_size", 72)
	game_title.add_theme_color_override("font_color", Color.WHITE)
	game_title.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.30))
	game_title.add_theme_constant_override("shadow_offset_x", 0)
	game_title.add_theme_constant_override("shadow_offset_y", 4)
	_apply_font(game_title, _font_black)
	title_box.add_child(game_title)

	var pill_row := HBoxContainer.new()
	pill_row.alignment = BoxContainer.ALIGNMENT_CENTER
	pill_row.add_theme_constant_override("separation", 14)
	title_box.add_child(pill_row)

	var form_pill := _make_status_pill()
	pill_row.add_child(form_pill)
	_form_pill_lbl = Label.new()
	_form_pill_lbl.text = "Form: Knight"
	_form_pill_lbl.add_theme_font_size_override("font_size", 30)
	_form_pill_lbl.add_theme_color_override("font_color", Color("ffe074"))
	_apply_font(_form_pill_lbl, _font_bold)
	form_pill.add_child(_form_pill_lbl)

	var targets_pill := _make_status_pill()
	pill_row.add_child(targets_pill)
	_targets_pill_lbl = Label.new()
	_targets_pill_lbl.text = "Targets: 0"
	_targets_pill_lbl.add_theme_font_size_override("font_size", 30)
	_targets_pill_lbl.add_theme_color_override("font_color", Color.WHITE)
	_apply_font(_targets_pill_lbl, _font_bold)
	targets_pill.add_child(_targets_pill_lbl)

	# --- 3D BOARD ---
	var board_holder := Control.new()
	board_holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_vbox.add_child(board_holder)

	_board_view = MorphChainBoardView.new()
	_board_view.set_anchors_preset(Control.PRESET_FULL_RECT)
	_board_view.capture_requested.connect(_on_capture_requested)
	board_holder.add_child(_board_view)

	_loading_lbl = Label.new()
	_loading_lbl.text = "Forging puzzle..."
	_loading_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_loading_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_loading_lbl.set_anchors_preset(Control.PRESET_FULL_RECT)
	_loading_lbl.add_theme_font_size_override("font_size", 34)
	_loading_lbl.add_theme_color_override("font_color", Color(1, 1, 1, 0.85))
	_apply_font(_loading_lbl, _font_bold)
	_loading_lbl.visible = false
	board_holder.add_child(_loading_lbl)

	# --- BOTTOM CONTROLS ---
	var bottom_bar := HBoxContainer.new()
	bottom_bar.alignment = BoxContainer.ALIGNMENT_CENTER
	bottom_bar.add_theme_constant_override("separation", 72)
	bottom_bar.custom_minimum_size = Vector2(0, 204)
	root_vbox.add_child(bottom_bar)

	_hint_btn = CircleIconButton.new()
	_hint_btn.icon_kind = CircleIconButton.IconKind.HINT
	_hint_btn.pressed.connect(_on_hint_pressed)
	bottom_bar.add_child(_hint_btn)

	_undo_btn = CircleIconButton.new()
	_undo_btn.icon_kind = CircleIconButton.IconKind.UNDO
	_undo_btn.pressed.connect(_on_undo_pressed)
	bottom_bar.add_child(_undo_btn)

	# --- FLOATING VICTORY BANNER ---
	_victory_banner = Label.new()
	_victory_banner.text = "CHAIN COMPLETE!"
	_victory_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_victory_banner.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_victory_banner.offset_left = -380
	_victory_banner.offset_right = 380
	_victory_banner.offset_top = 420
	_victory_banner.offset_bottom = 520
	_victory_banner.add_theme_font_size_override("font_size", 66)
	_victory_banner.add_theme_color_override("font_color", Color("ffe074"))
	_victory_banner.add_theme_color_override("font_outline_color", Color(0.08, 0.12, 0.10, 0.92))
	_victory_banner.add_theme_constant_override("outline_size", 10)
	_victory_banner.visible = false
	_victory_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_apply_font(_victory_banner, _font_black)
	add_child(_victory_banner)

	# --- HOW TO PLAY MODAL ---
	_help_popup = HowToPlayPopup.new()
	_help_popup.set_rules(
		"Morph Chain",
		[
			["1", "Capture to Transform", "Every move captures an enemy Black piece, turning you into that piece."],
			["2", "Plan Your Order", "Sliding pieces stop on obstacles. Clear the board until 0 targets remain."],
			["3", "Hint & Undo", "Tap Hint to reveal the next target, or Undo anytime from a dead end."],
		],
		"TRANSFORM PUZZLE"
	)
	add_child(_help_popup)


func _make_status_pill() -> PanelContainer:
	var pill := PanelContainer.new()
	var psb := StyleBoxFlat.new()
	psb.bg_color = Color(0, 0, 0, 0.24)
	psb.border_color = Color(1, 1, 1, 0.16)
	psb.set_border_width_all(2)
	psb.set_corner_radius_all(22)
	psb.content_margin_left = 22
	psb.content_margin_right = 22
	psb.content_margin_top = 8
	psb.content_margin_bottom = 8
	pill.add_theme_stylebox_override("panel", psb)
	return pill


func _apply_safe_area_margins() -> void:
	if _root_margin == null:
		return
	var win_sz := Vector2(DisplayServer.window_get_size())
	var safe := DisplayServer.get_display_safe_area()
	var top_px: float = 0.0
	var bottom_px: float = 0.0
	if safe.size.x > 0 and safe.size.y > 0 and win_sz.y > 0.0 and size.y > 0.0:
		var scale_y: float = size.y / win_sz.y
		top_px = clampf(float(safe.position.y) * scale_y, 0.0, 220.0)
		bottom_px = clampf((win_sz.y - float(safe.position.y + safe.size.y)) * scale_y, 0.0, 180.0)
	_root_margin.add_theme_constant_override("margin_top", int(clampf(top_px + 20.0, 68.0, 190.0)))
	_root_margin.add_theme_constant_override("margin_bottom", int(clampf(bottom_px + 28.0, 46.0, 170.0)))


func _load_level(lv: int) -> void:
	_active_level = maxi(1, lv)
	_level_finished = false
	_dead_end = false
	_hint_stage = 0
	_cached_hint = {}
	_victory_banner.visible = false
	_set_dead_end_visual(false)
	_level_lbl.text = "Level %d" % _active_level

	_cache_mutex.lock()
	var cached: Variant = _level_cache.get(_active_level, null)
	_cache_mutex.unlock()

	if cached is Dictionary:
		_apply_generated_level(cached)
		_prefetch_level(_active_level + 1)
		return

	_loading_lbl.visible = true
	_board_view.input_enabled = false
	_start_generation_task(_active_level, true)
	_prefetch_level(_active_level + 1)


func _prefetch_level(lv: int) -> void:
	_cache_mutex.lock()
	var has_it: bool = _level_cache.has(lv) or _in_flight.has(lv)
	_cache_mutex.unlock()
	if not has_it:
		_start_generation_task(lv, false)


func _start_generation_task(lv: int, apply_when_done: bool) -> void:
	_cache_mutex.lock()
	if _in_flight.has(lv):
		_cache_mutex.unlock()
		return
	var tid: int = WorkerThreadPool.add_task(
		_worker_generate.bind(lv, apply_when_done),
		apply_when_done,
		"MorphChainGen_%d" % lv
	)
	_in_flight[lv] = tid
	_cache_mutex.unlock()


func _worker_generate(lv: int, apply_when_done: bool) -> void:
	var data := MorphChainGenerator.generate_level(lv)
	_cache_mutex.lock()
	_level_cache[lv] = data
	_in_flight.erase(lv)
	_cache_mutex.unlock()
	if apply_when_done:
		call_deferred("_on_level_generated", lv, data)


func _on_level_generated(lv: int, data: Dictionary) -> void:
	if lv != _active_level:
		return
	_loading_lbl.visible = false
	_apply_generated_level(data)


func _apply_generated_level(data: Dictionary) -> void:
	_loading_lbl.visible = false
	var gen_board: MorphChainBoard = data.get("board", null)
	if gen_board == null:
		return
	_initial_board = gen_board.clone()
	_board = gen_board.clone()
	_board_view.set_board(_board)
	_board_view.input_enabled = true
	_refresh_hud()


func _refresh_hud() -> void:
	if _board == null:
		return
	var p_name := MorphChainBoard.piece_type_name(_board.active_type)
	var suffix := " (↑)" if _board.active_type == ChessConstants.TYPE_PAWN else ""
	_form_pill_lbl.text = "Form: %s%s" % [p_name, suffix]
	_targets_pill_lbl.text = "Targets: %d" % _board.targets_remaining()
	_undo_btn.disabled = _board.move_history.is_empty() or _level_finished
	_hint_btn.disabled = _level_finished or _dead_end
	_undo_btn.queue_redraw()
	_hint_btn.queue_redraw()


func _on_capture_requested(to_sq: int) -> void:
	if _board == null or _level_finished:
		return
	var rec := _board.apply_capture(to_sq)
	if rec.is_empty():
		return

	_hint_stage = 0
	_cached_hint = {}
	_board_view.input_enabled = false
	_sfx.play_capture()
	if SaveManager.sound_enabled:
		Input.vibrate_handheld(16)

	_board_view.play_capture_animation(rec, func():
		_refresh_hud()
		if _board.is_solved():
			_handle_victory()
		elif _board.is_dead_end():
			_handle_dead_end()
		else:
			_board_view.input_enabled = true
	)


func _handle_victory() -> void:
	_level_finished = true
	_board_view.input_enabled = false
	_set_dead_end_visual(false)
	_board_view.trigger_shake(0.06, 0.18)
	_sfx.play_win()
	if SaveManager.sound_enabled:
		Input.vibrate_handheld(30)

	SaveManager.mark_morph_chain_completed(_active_level)

	_victory_banner.visible = true
	_victory_banner.scale = Vector2(0.76, 0.76)
	_victory_banner.modulate.a = 0.0
	_victory_banner.pivot_offset = _victory_banner.size * 0.5
	var btw := create_tween().set_parallel(true)
	btw.tween_property(_victory_banner, "modulate:a", 1.0, 0.18)
	btw.tween_property(_victory_banner, "scale", Vector2.ONE, 0.34).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

	var next_timer := get_tree().create_timer(1.15)
	next_timer.timeout.connect(func():
		_load_level(_active_level + 1)
	)


func _handle_dead_end() -> void:
	_dead_end = true
	_board_view.input_enabled = true
	_set_dead_end_visual(true)
	_sfx.play_fail()
	_refresh_hud()


func _set_dead_end_visual(enabled: bool) -> void:
	_board_view.set_greyscale(enabled)
	if _bg_gray_tween and _bg_gray_tween.is_valid():
		_bg_gray_tween.kill()
	if _bg_mat != null:
		_bg_gray_tween = create_tween()
		_bg_gray_tween.tween_method(
			func(v: float): _bg_mat.set_shader_parameter("desaturate", v),
			float(_bg_mat.get_shader_parameter("desaturate")),
			1.0 if enabled else 0.0,
			0.30
		)
	if _undo_pulse_tween and _undo_pulse_tween.is_valid():
		_undo_pulse_tween.kill()
		_undo_btn.scale = Vector2.ONE
	if enabled:
		_undo_btn.pivot_offset = _undo_btn.size * 0.5
		_undo_pulse_tween = create_tween().set_loops()
		_undo_pulse_tween.tween_property(_undo_btn, "scale", Vector2(1.09, 1.09), 0.42).set_trans(Tween.TRANS_SINE)
		_undo_pulse_tween.tween_property(_undo_btn, "scale", Vector2.ONE, 0.42).set_trans(Tween.TRANS_SINE)


func _on_hint_pressed() -> void:
	if _board == null or _level_finished or _dead_end:
		return
	if _cached_hint.is_empty():
		_cached_hint = MorphChainSolver.solve_from_state(_board, 15000)
	var path: Array = _cached_hint.get("path", [])
	if not bool(_cached_hint.get("solvable", false)) or path.is_empty():
		_handle_dead_end()
		return
	_hint_stage = mini(2, _hint_stage + 1)
	_sfx.play_hint(_hint_stage)
	_board_view.show_hint_target(int(path[0]), _hint_stage)


func _on_undo_pressed() -> void:
	if _board == null or _level_finished:
		return
	if _board.undo():
		_dead_end = false
		_hint_stage = 0
		_cached_hint = {}
		_set_dead_end_visual(false)
		_sfx.play_undo()
		_board_view.sync_pieces_from_board()
		_board_view.input_enabled = true
		_refresh_hud()


func _on_restart_pressed() -> void:
	if _initial_board == null:
		return
	_sfx.play_ui_tap()
	_level_finished = false
	_dead_end = false
	_hint_stage = 0
	_cached_hint = {}
	_victory_banner.visible = false
	_set_dead_end_visual(false)
	_board = _initial_board.clone()
	_board_view.set_board(_board)
	_board_view.input_enabled = true
	_refresh_hud()


func _on_help_pressed() -> void:
	_sfx.play_ui_tap()
	_help_popup.show_modal()


func _toggle_sound() -> void:
	SaveManager.sound_enabled = not SaveManager.sound_enabled
	SaveManager.save_progress()
	_sfx.set_sound_enabled(SaveManager.sound_enabled)
	if SaveManager.sound_enabled:
		_sfx.play_ui_tap()
	_sound_btn.icon_kind = CircleIconButton.IconKind.SOUND_ON if SaveManager.sound_enabled else CircleIconButton.IconKind.SOUND_OFF
	_sound_btn.queue_redraw()


func _on_menu_pressed() -> void:
	_sfx.play_ui_tap()
	if SaveManager.sound_enabled:
		Input.vibrate_handheld(12)
	SceneTransition.change_scene("res://scenes/Hub.tscn", SceneTransition.Style.HEX_IRIS, Color("111822"), 0.24, 0.32)
