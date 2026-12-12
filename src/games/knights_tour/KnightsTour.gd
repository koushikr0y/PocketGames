extends Control

## Knight's Tour (Path Brain Puzzle) scene controller: cutout 3D boards,
## legal L-jump dots, numbered trail + tap-trail backtracking, greyscale dead-end recovery, and Hints.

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
var _tiles_pill_lbl: Label
var _victory_banner: Label
var _loading_lbl: Label

var _board_view: KnightsTourBoardView
var _hint_btn: CircleIconButton
var _undo_btn: CircleIconButton
var _undo_pulse_tween: Tween
var _sound_btn: CircleIconButton
var _help_popup: HowToPlayPopup
var _sfx: SoundFX

var _active_level: int = 1
var _initial_board: KnightsTourBoard = null
var _board: KnightsTourBoard = null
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
	_load_level(SaveManager.knights_tour_current_level)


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

	# Forest Sage matte felt background (Knight's Tour signature color)
	_bg = ColorRect.new()
	_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg_sh := Shader.new()
	bg_sh.code = """
shader_type canvas_item;
uniform vec4 base_color : source_color = vec4(0.235, 0.420, 0.325, 1.0);
uniform float desaturate : hint_range(0.0, 1.0) = 0.0;
void fragment() {
	float d = length((UV - vec2(0.5, 0.45)) * vec2(1.0, 0.85));
	float glow = exp(-d * d * 4.2) * 0.14;
	float edge_shade = smoothstep(0.38, 1.05, d) * 0.22;
	vec3 col = clamp(base_color.rgb * (1.0 - edge_shade) + vec3(glow), 0.0, 1.0);
	float lum = dot(col, vec3(0.299, 0.587, 0.114));
	COLOR = vec4(mix(col, vec3(lum * 0.82), desaturate), 1.0);
}
"""
	_bg_mat = ShaderMaterial.new()
	_bg_mat.shader = bg_sh
	_bg_mat.set_shader_parameter("base_color", ChessConstants.THEME_COLORS[5])
	_bg_mat.set_shader_parameter("desaturate", 0.0)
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
	title_box.add_theme_constant_override("separation", 6)
	top_bar.add_child(title_box)

	_level_lbl = Label.new()
	_level_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_level_lbl.text = "Level 1"
	_level_lbl.add_theme_font_size_override("font_size", 36)
	_level_lbl.add_theme_color_override("font_color", Color(1, 1, 1, 0.86))
	_level_lbl.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.25))
	_level_lbl.add_theme_constant_override("shadow_offset_y", 2)
	_apply_font(_level_lbl, _font_bold)
	title_box.add_child(_level_lbl)

	var title_lbl := Label.new()
	title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_lbl.text = "Knight's Tour"
	title_lbl.add_theme_font_size_override("font_size", 72)
	title_lbl.add_theme_color_override("font_color", Color.WHITE)
	title_lbl.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.30))
	title_lbl.add_theme_constant_override("shadow_offset_y", 6)
	title_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.20))
	title_lbl.add_theme_constant_override("outline_size", 6)
	_apply_font(title_lbl, _font_black)
	title_box.add_child(title_lbl)

	var pill_center := CenterContainer.new()
	title_box.add_child(pill_center)

	var pill_panel := PanelContainer.new()
	var pill_sb := StyleBoxFlat.new()
	pill_sb.bg_color = Color(0, 0, 0, 0.24)
	pill_sb.border_color = Color(1, 1, 1, 0.16)
	pill_sb.set_border_width_all(2)
	pill_sb.set_corner_radius_all(24)
	pill_sb.set_content_margin_all(10)
	pill_sb.content_margin_left = 30
	pill_sb.content_margin_right = 30
	pill_panel.add_theme_stylebox_override("panel", pill_sb)
	pill_center.add_child(pill_panel)

	_tiles_pill_lbl = Label.new()
	_tiles_pill_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_tiles_pill_lbl.text = "Tiles left: 11"
	_tiles_pill_lbl.add_theme_font_size_override("font_size", 30)
	_tiles_pill_lbl.add_theme_color_override("font_color", Color(1, 1, 1, 0.94))
	_apply_font(_tiles_pill_lbl, _font_bold)
	pill_panel.add_child(_tiles_pill_lbl)

	# --- 3D BOARD AREA ---
	var board_holder := Control.new()
	board_holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_vbox.add_child(board_holder)

	_board_view = KnightsTourBoardView.new()
	_board_view.set_anchors_preset(Control.PRESET_FULL_RECT)
	_board_view.square_tapped.connect(_on_square_tapped)
	board_holder.add_child(_board_view)

	_victory_banner = Label.new()
	_victory_banner.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_victory_banner.offset_top = 18
	_victory_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_victory_banner.add_theme_font_size_override("font_size", 52)
	_victory_banner.add_theme_color_override("font_color", Color("ffe074"))
	_victory_banner.add_theme_color_override("font_outline_color", Color(0.06, 0.14, 0.08, 0.90))
	_victory_banner.add_theme_constant_override("outline_size", 9)
	_victory_banner.visible = false
	_victory_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_apply_font(_victory_banner, _font_black)
	board_holder.add_child(_victory_banner)

	_loading_lbl = Label.new()
	_loading_lbl.set_anchors_preset(Control.PRESET_CENTER)
	_loading_lbl.text = "Carving Board..."
	_loading_lbl.add_theme_font_size_override("font_size", 32)
	_loading_lbl.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0, 0.90))
	_loading_lbl.visible = false
	_apply_font(_loading_lbl, _font_bold)
	board_holder.add_child(_loading_lbl)

	# --- BOTTOM CONTROLS ---
	var bottom_bar := HBoxContainer.new()
	bottom_bar.custom_minimum_size = Vector2(0, 204)
	bottom_bar.alignment = BoxContainer.ALIGNMENT_CENTER
	bottom_bar.add_theme_constant_override("separation", 72)
	root_vbox.add_child(bottom_bar)

	_hint_btn = CircleIconButton.new()
	_hint_btn.icon_kind = CircleIconButton.IconKind.HINT
	_hint_btn.circle_mode = true
	_hint_btn.pressed.connect(_on_hint_pressed)
	bottom_bar.add_child(_hint_btn)

	_undo_btn = CircleIconButton.new()
	_undo_btn.icon_kind = CircleIconButton.IconKind.UNDO
	_undo_btn.circle_mode = true
	_undo_btn.pressed.connect(_on_undo_pressed)
	bottom_bar.add_child(_undo_btn)

	# --- HELP MODAL ---
	_help_popup = HowToPlayPopup.new()
	_help_popup.set_rules("Knight's Tour", [
		["1", "Visit Every Tile", "Leap in L-shapes to visit every tile once."],
		["2", "Tap Trail to Rewind", "Tap any numbered tile or Undo anytime."],
		["3", "Hint Preview", "Tap Hint once for the next jump, twice for 3 steps."],
	], "PATH BRAIN PUZZLE")
	add_child(_help_popup)


func _make_stat_pill(caption: String, val_txt: String) -> Dictionary:
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.0, 0.0, 0.0, 0.24)
	sb.border_color = Color(1.0, 1.0, 1.0, 0.16)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(20)
	sb.content_margin_left = 20
	sb.content_margin_right = 20
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	panel.add_theme_stylebox_override("panel", sb)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 10)
	panel.add_child(hbox)

	var cap_lbl := Label.new()
	cap_lbl.text = caption
	cap_lbl.add_theme_font_size_override("font_size", 20)
	cap_lbl.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0, 0.68))
	_apply_font(cap_lbl, _font_bold)
	hbox.add_child(cap_lbl)

	var val_lbl := Label.new()
	val_lbl.text = val_txt
	val_lbl.add_theme_font_size_override("font_size", 26)
	val_lbl.add_theme_color_override("font_color", Color.WHITE)
	_apply_font(val_lbl, _font_black)
	hbox.add_child(val_lbl)

	return { "panel": panel, "val_lbl": val_lbl }


func _load_level(lv: int) -> void:
	_active_level = maxi(1, lv)
	_level_finished = false
	_hint_stage = 0
	_cached_hint = {}
	_victory_banner.visible = false
	_exit_dead_end()
	_board_view.input_enabled = false
	_update_hud()

	_cache_mutex.lock()
	var cached: Variant = _level_cache.get(_active_level, null)
	_cache_mutex.unlock()

	if cached is Dictionary:
		_on_level_ready(_active_level, cached)
		_prefetch_level(_active_level + 1)
		return

	if _active_level <= KnightsTourGenerator.STARTER_LAYOUTS.size():
		var gen := KnightsTourGenerator.generate_level(_active_level)
		_cache_mutex.lock()
		_level_cache[_active_level] = gen
		_cache_mutex.unlock()
		_on_level_ready(_active_level, gen)
		_prefetch_level(_active_level + 1)
		return

	_loading_lbl.visible = true
	_start_generation_task(_active_level, true)
	_prefetch_level(_active_level + 1)


func _prefetch_level(lv: int) -> void:
	_cache_mutex.lock()
	var has_it: bool = _level_cache.has(lv) or _in_flight.has(lv)
	_cache_mutex.unlock()
	if not has_it:
		_start_generation_task(lv, false)


func _start_generation_task(lv: int, emit_ready: bool) -> void:
	_cache_mutex.lock()
	if _in_flight.has(lv):
		_cache_mutex.unlock()
		return
	var tid: int = WorkerThreadPool.add_task(
		_worker_generate.bind(lv, emit_ready),
		emit_ready,
		"KnightsTourGen_%d" % lv
	)
	_in_flight[lv] = tid
	_cache_mutex.unlock()


func _worker_generate(lv: int, emit_ready: bool) -> void:
	var gen := KnightsTourGenerator.generate_level(lv)
	_cache_mutex.lock()
	_level_cache[lv] = gen
	_in_flight.erase(lv)
	_cache_mutex.unlock()
	if emit_ready and is_inside_tree():
		call_deferred("_on_level_ready", lv, gen)


func _on_level_ready(lv: int, data: Dictionary) -> void:
	if lv != _active_level or not is_inside_tree():
		return
	_loading_lbl.visible = false
	var raw_board: KnightsTourBoard = data.get("board", null)
	if raw_board == null:
		return
	_initial_board = raw_board.clone()
	_board = raw_board.clone()
	_board_view.set_board(_board, true)
	_board_view.input_enabled = true
	_update_hud()


func _on_square_tapped(sq: int) -> void:
	if _level_finished or _board == null:
		return

	# Allow stepping forward to a legal unvisited L-jump
	if _board.step_to(sq):
		_hint_stage = 0
		_cached_hint = {}
		_board_view.clear_hint()
		_board_view.move_knight_to(sq)
		_sfx.play_move()
		if SaveManager.sound_enabled:
			Input.vibrate_handheld(10)
		_update_hud()

		if _board.is_solved():
			_handle_victory()
		elif _board.is_dead_end():
			_enter_dead_end()
		return

	# Or tapping any earlier visited numbered tile rewinds straight back to that step!
	if _board.rewind_to_square(sq):
		_exit_dead_end()
		_hint_stage = 0
		_cached_hint = {}
		_board_view.clear_hint()
		_board_view.move_knight_to(sq)
		_sfx.play_undo()
		_update_hud()


func _on_undo_pressed() -> void:
	if _level_finished or _board == null or _board.path.size() <= 1:
		return
	var prev_sq := _board.undo_step()
	if prev_sq != -1:
		_exit_dead_end()
		_hint_stage = 0
		_cached_hint = {}
		_board_view.clear_hint()
		_board_view.move_knight_to(prev_sq)
		_sfx.play_undo()
		_update_hud()


func _on_hint_pressed() -> void:
	if _level_finished or _board == null:
		return
	if _cached_hint.is_empty():
		_cached_hint = KnightsTourSolver.get_hint(_board)
	if bool(_cached_hint.get("dead_branch", true)):
		_sfx.play_fail()
		_pulse_undo_btn()
		return
	_hint_stage = 1 if _hint_stage == 0 else 2
	_sfx.play_hint(_hint_stage)
	_board_view.show_hint(_cached_hint, _hint_stage)


func _on_restart_pressed() -> void:
	if _level_finished or _initial_board == null:
		return
	_sfx.play_ui_tap()
	_exit_dead_end()
	_hint_stage = 0
	_cached_hint = {}
	_board = _initial_board.clone()
	_board_view.set_board(_board, true)
	_board_view.input_enabled = true
	_update_hud()


func _enter_dead_end() -> void:
	_dead_end = true
	_sfx.play_fail()
	_set_bg_greyscale(true)
	_board_view.set_greyscale(true)
	_pulse_undo_btn()


func _exit_dead_end() -> void:
	_dead_end = false
	if _undo_pulse_tween and _undo_pulse_tween.is_valid():
		_undo_pulse_tween.kill()
	if _undo_btn != null:
		_undo_btn.scale = Vector2.ONE
	_set_bg_greyscale(false)
	if _board_view != null:
		_board_view.set_greyscale(false)


func _pulse_undo_btn() -> void:
	if _undo_pulse_tween and _undo_pulse_tween.is_valid():
		_undo_pulse_tween.kill()
	if _undo_btn == null or _undo_btn.disabled:
		return
	_undo_btn.pivot_offset = _undo_btn.size * 0.5
	_undo_pulse_tween = create_tween().set_loops()
	_undo_pulse_tween.tween_property(_undo_btn, "scale", Vector2(1.10, 1.10), 0.45).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_undo_pulse_tween.tween_property(_undo_btn, "scale", Vector2.ONE, 0.45).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func _set_bg_greyscale(enabled: bool) -> void:
	if _bg_mat == null:
		return
	if _bg_gray_tween and _bg_gray_tween.is_valid():
		_bg_gray_tween.kill()
	var target: float = 0.88 if enabled else 0.0
	var current: float = float(_bg_mat.get_shader_parameter("desaturate"))
	_bg_gray_tween = create_tween()
	_bg_gray_tween.tween_method(
		func(v: float): _bg_mat.set_shader_parameter("desaturate", v),
		current,
		target,
		0.26
	)


func _handle_victory() -> void:
	_level_finished = true
	_exit_dead_end()
	_board_view.play_victory_wave()
	_sfx.play_win()
	if SaveManager.sound_enabled:
		Input.vibrate_handheld(28)

	_victory_banner.text = "TOUR COMPLETE!"
	_victory_banner.visible = true
	_victory_banner.pivot_offset = _victory_banner.size * 0.5
	_victory_banner.scale = Vector2(0.65, 0.65)
	_victory_banner.modulate.a = 0.0
	var tw := create_tween().set_parallel(true)
	tw.tween_property(_victory_banner, "scale", Vector2.ONE, 0.28).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(_victory_banner, "modulate:a", 1.0, 0.18)

	SaveManager.mark_knights_tour_completed(_active_level)
	_prefetch_level(_active_level + 1)

	await get_tree().create_timer(1.25).timeout
	if is_inside_tree() and not SceneTransition.is_transitioning():
		_load_level(_active_level + 1)


func _update_hud() -> void:
	_level_lbl.text = "Level %d" % _active_level
	if _board != null:
		var remaining: int = maxi(0, _board.active_count() - _board.path.size())
		_tiles_pill_lbl.text = "Tiles left: %d" % remaining if remaining > 0 else "Tour Complete!"
		_undo_btn.disabled = _board.path.size() <= 1 or _level_finished
		_hint_btn.disabled = _level_finished or _dead_end
	else:
		_undo_btn.disabled = true
		_hint_btn.disabled = true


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
	_root_margin.add_theme_constant_override("margin_top", int(clampf(top_px + 28.0, 96.0, 210.0)))
	_root_margin.add_theme_constant_override("margin_bottom", int(clampf(bottom_px + 56.0, 112.0, 220.0)))


func _on_menu_pressed() -> void:
	if SceneTransition.is_transitioning():
		return
	_sfx.play_ui_tap()
	_board_view.input_enabled = false
	SceneTransition.change_scene("res://scenes/Hub.tscn", SceneTransition.Style.CHESS_GRID, Color("111822"), 0.26, 0.34)


func _on_help_pressed() -> void:
	_sfx.play_ui_tap()
	if _help_popup != null:
		_help_popup.show_modal()


func _toggle_sound() -> void:
	SaveManager.sound_enabled = not SaveManager.sound_enabled
	SaveManager.save_progress()
	_sfx.set_sound_enabled(SaveManager.sound_enabled)
	if SaveManager.sound_enabled:
		_sfx.play_ui_tap()
	_sound_btn.icon_kind = CircleIconButton.IconKind.SOUND_ON if SaveManager.sound_enabled else CircleIconButton.IconKind.SOUND_OFF
	_sound_btn.queue_redraw()
