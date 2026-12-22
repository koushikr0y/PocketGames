extends Control

## Root scene controller orchestrating gameplay, live MateSolver defense,
## undo stack, hints, promotion, endless progression, and portrait HUD.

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
var _bottom_bar: HBoxContainer
var _level_lbl: Label
var _mate_lbl: Label
var _moves_pill: Label
var _pill_panel: PanelContainer
var _checkmate_banner: Label
var _loading_lbl: Label

var _board_view: BoardView
var _hint_btn: CircleIconButton
var _undo_btn: CircleIconButton
var _help_btn: CircleIconButton
var _sound_btn: CircleIconButton
var _undo_pulse_tween: Tween

var _promo_popup: PromotionPopup
var _help_popup: HowToPlayPopup
var _sfx: SoundFX

var _solver: MateSolver = MateSolver.new()

var _active_level: int = 1
var _target_mate_n: int = 1
var _moves_left: int = 1
var _initial_state: ChessState = null
var _current_state: ChessState = null
var _history: Array[Dictionary] = [] # [{ "state": ChessState, "moves_left": int }]
var _pending_promo_from: int = -1
var _pending_promo_to: int = -1
var _level_finished: bool = false
var _ai_thinking: bool = false
var _hint_stage: int = 0
var _cached_hint_move: int = 0
var _undo_prompt_seq: int = 0


func _ready() -> void:
	if ResourceLoader.exists(FONT_BLACK_PATH):
		_font_black = load(FONT_BLACK_PATH)
	if ResourceLoader.exists(FONT_BOLD_PATH):
		_font_bold = load(FONT_BOLD_PATH)
	if ResourceLoader.exists(FONT_MED_PATH):
		_font_medium = load(FONT_MED_PATH)
	_build_ui()
	resized.connect(_apply_safe_area_margins)
	call_deferred("_apply_safe_area_margins")
	LevelManager.level_ready.connect(_on_level_ready)
	_load_level(SaveManager.current_level)


func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			if _board_view != null and not _board_view.get_global_rect().has_point(mb.position):
				_board_view.clear_selection()


func _build_ui() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)

	_bg = ColorRect.new()
	_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bg.color = ChessConstants.THEME_COLORS[0]
	var bg_shader := Shader.new()
	bg_shader.code = """
shader_type canvas_item;
uniform float desaturate : hint_range(0.0, 1.0) = 0.0;
void fragment() {
	vec2 d = (UV - vec2(0.5, 0.48)) * vec2(1.0, 1.35);
	float dist = clamp(length(d), 0.0, 1.0);
	float vignette = mix(1.08, 0.78, smoothstep(0.15, 0.95, dist));
	vec3 col = COLOR.rgb * vignette;
	float lum = dot(col, vec3(0.299, 0.587, 0.114));
	vec3 gray = vec3(lum * 0.75);
	COLOR = vec4(mix(col, gray, desaturate), COLOR.a);
}
"""
	_bg_mat = ShaderMaterial.new()
	_bg_mat.shader = bg_shader
	_bg_mat.set_shader_parameter("desaturate", 0.0)
	_bg.material = _bg_mat
	add_child(_bg)

	_sfx = SoundFX.new()
	add_child(_sfx)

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

	_help_btn = CircleIconButton.new()
	_help_btn.custom_minimum_size = Vector2(104, 104)
	_help_btn.icon_kind = CircleIconButton.IconKind.HELP
	_help_btn.circle_mode = false
	_help_btn.pressed.connect(_on_help_pressed)
	right_tools.add_child(_help_btn)

	var restart_btn := CircleIconButton.new()
	restart_btn.custom_minimum_size = Vector2(104, 104)
	restart_btn.icon_kind = CircleIconButton.IconKind.RESTART
	restart_btn.circle_mode = false
	restart_btn.pressed.connect(_restart_level)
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
	if _font_bold != null:
		_level_lbl.add_theme_font_override("font", _font_bold)
	title_box.add_child(_level_lbl)

	_mate_lbl = Label.new()
	_mate_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_mate_lbl.text = "Mate in 1"
	_mate_lbl.add_theme_font_size_override("font_size", 76)
	_mate_lbl.add_theme_color_override("font_color", Color.WHITE)
	_mate_lbl.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.30))
	_mate_lbl.add_theme_constant_override("shadow_offset_y", 6)
	_mate_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.20))
	_mate_lbl.add_theme_constant_override("outline_size", 6)
	if _font_black != null:
		_mate_lbl.add_theme_font_override("font", _font_black)
	title_box.add_child(_mate_lbl)

	var pill_center := CenterContainer.new()
	title_box.add_child(pill_center)

	_pill_panel = PanelContainer.new()
	var pill_sb := StyleBoxFlat.new()
	pill_sb.bg_color = Color(0, 0, 0, 0.24)
	pill_sb.border_color = Color(1, 1, 1, 0.16)
	pill_sb.set_border_width_all(2)
	pill_sb.set_corner_radius_all(24)
	pill_sb.set_content_margin_all(10)
	pill_sb.content_margin_left = 30
	pill_sb.content_margin_right = 30
	_pill_panel.add_theme_stylebox_override("panel", pill_sb)
	pill_center.add_child(_pill_panel)

	_moves_pill = Label.new()
	_moves_pill.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_moves_pill.text = "Moves left: 1"
	_moves_pill.add_theme_font_size_override("font_size", 30)
	_moves_pill.add_theme_color_override("font_color", Color(1, 1, 1, 0.94))
	if _font_bold != null:
		_moves_pill.add_theme_font_override("font", _font_bold)
	_pill_panel.add_child(_moves_pill)

	# --- BOARD AREA ---
	var board_holder := Control.new()
	board_holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_vbox.add_child(board_holder)

	_board_view = BoardView.new()
	_board_view.set_anchors_preset(Control.PRESET_FULL_RECT)
	_board_view.move_attempted.connect(_on_player_move_attempted)
	_board_view.piece_selected.connect(func(sq: int):
		if sq != -1:
			_sfx.play_select()
			_haptic(10)
	)
	board_holder.add_child(_board_view)

	_checkmate_banner = Label.new()
	_checkmate_banner.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_checkmate_banner.offset_top = 24
	_checkmate_banner.text = "CHECKMATE!"
	_checkmate_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_checkmate_banner.add_theme_font_size_override("font_size", 64)
	_checkmate_banner.add_theme_color_override("font_color", Color("ffe074"))
	_checkmate_banner.add_theme_color_override("font_outline_color", Color(0.18, 0.10, 0.02, 0.85))
	_checkmate_banner.add_theme_constant_override("outline_size", 10)
	_checkmate_banner.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.45))
	_checkmate_banner.add_theme_constant_override("shadow_offset_y", 6)
	_checkmate_banner.visible = false
	_checkmate_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _font_black != null:
		_checkmate_banner.add_theme_font_override("font", _font_black)
	board_holder.add_child(_checkmate_banner)

	_loading_lbl = Label.new()
	_loading_lbl.set_anchors_preset(Control.PRESET_CENTER)
	_loading_lbl.text = "Preparing Puzzle..."
	_loading_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_loading_lbl.add_theme_font_size_override("font_size", 36)
	_loading_lbl.add_theme_color_override("font_color", Color(1, 1, 1, 0.85))
	_loading_lbl.visible = false
	if _font_bold != null:
		_loading_lbl.add_theme_font_override("font", _font_bold)
	board_holder.add_child(_loading_lbl)

	# --- BOTTOM CONTROLS ---
	_bottom_bar = HBoxContainer.new()
	_bottom_bar.custom_minimum_size = Vector2(0, 204)
	_bottom_bar.alignment = BoxContainer.ALIGNMENT_CENTER
	_bottom_bar.add_theme_constant_override("separation", 72)
	root_vbox.add_child(_bottom_bar)

	_hint_btn = CircleIconButton.new()
	_hint_btn.icon_kind = CircleIconButton.IconKind.HINT
	_hint_btn.circle_mode = true
	_hint_btn.pressed.connect(_on_hint_pressed)
	_bottom_bar.add_child(_hint_btn)

	_undo_btn = CircleIconButton.new()
	_undo_btn.icon_kind = CircleIconButton.IconKind.UNDO
	_undo_btn.circle_mode = true
	_undo_btn.pressed.connect(_on_undo_pressed)
	_bottom_bar.add_child(_undo_btn)

	# --- MODALS ---
	_promo_popup = PromotionPopup.new()
	_promo_popup.piece_chosen.connect(_on_promotion_chosen)
	_promo_popup.cancelled.connect(func():
		_pending_promo_from = -1
		_pending_promo_to = -1
	)
	add_child(_promo_popup)

	_help_popup = HowToPlayPopup.new()
	_help_popup.set_rules("Royal Mate", [
		["1", "Checkmate in N", "Deliver checkmate before Moves Left runs out."],
		["2", "Tap Piece, Tap Dot", "Tap any White piece, then tap a glowing square."],
		["3", "Hint & Undo", "Tap Hint once for the piece, twice for the move."],
	], "TACTICAL CHESS")
	add_child(_help_popup)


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

	var margin_top: int = int(clampf(top_px + 28.0, 96.0, 210.0))
	var margin_bottom: int = int(clampf(bottom_px + 56.0, 112.0, 220.0))
	_root_margin.add_theme_constant_override("margin_top", margin_top)
	_root_margin.add_theme_constant_override("margin_bottom", margin_bottom)
	if _promo_popup != null:
		_promo_popup.set_bottom_margin(float(margin_bottom))


func _reset_transient_ui(clear_banner: bool = true) -> void:
	_hint_stage = 0
	_cached_hint_move = 0
	_undo_prompt_seq += 1
	if _promo_popup != null:
		_promo_popup.visible = false
	_exit_fail_state()
	if clear_banner and _checkmate_banner != null:
		_checkmate_banner.visible = false


func _load_level(level_num: int) -> void:
	_active_level = maxi(1, level_num)
	_level_finished = false
	_ai_thinking = false
	_history.clear()
	_reset_transient_ui()
	_board_view.input_enabled = false
	_loading_lbl.visible = true
	_update_hud()

	var spec := PuzzleGenerator.get_level_spec(_active_level)
	_tween_bg_color(ChessConstants.THEME_COLORS[int(spec.theme_index)])

	LevelManager.request_level(_active_level)


func _on_level_ready(level_num: int, data: Dictionary) -> void:
	if level_num != _active_level:
		return
	_loading_lbl.visible = false
	_target_mate_n = int(data.mate_in)
	_moves_left = _target_mate_n
	_initial_state = data.state.clone()
	_current_state = data.state.clone()
	_history.clear()
	_level_finished = false
	_ai_thinking = false
	_reset_transient_ui(false)

	_tween_bg_color(ChessConstants.THEME_COLORS[int(data.theme_index)])
	_board_view.set_puzzle_state(_current_state, true, true)
	_board_view.input_enabled = true
	_update_hud()


func _tween_bg_color(target: Color) -> void:
	var tw := create_tween()
	tw.tween_property(_bg, "color", target, 0.35)


func _update_hud() -> void:
	_level_lbl.text = "Level %d" % _active_level
	_mate_lbl.text = "Mate in %d" % _target_mate_n
	if _target_mate_n >= 4:
		_mate_lbl.add_theme_color_override("font_color", Color("ffd4cf"))
	else:
		_mate_lbl.add_theme_color_override("font_color", Color.WHITE)

	_moves_pill.text = "Moves left: %d" % _moves_left
	if _moves_left == 1 and not _level_finished:
		_moves_pill.add_theme_color_override("font_color", Color("ffd27d"))
	else:
		_moves_pill.add_theme_color_override("font_color", Color(1, 1, 1, 0.94))
	_undo_btn.disabled = _history.is_empty() or _ai_thinking or _level_finished
	_hint_btn.disabled = _level_finished or _ai_thinking or _current_state == null or _moves_left <= 0


func _pop_moves_pill() -> void:
	if _pill_panel == null:
		return
	_pill_panel.pivot_offset = _pill_panel.size * 0.5
	var tw := create_tween()
	tw.tween_property(_pill_panel, "scale", Vector2(1.14, 1.14), 0.08).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(_pill_panel, "scale", Vector2.ONE, 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _show_checkmate_banner() -> void:
	if _checkmate_banner == null:
		return
	_checkmate_banner.visible = true
	_checkmate_banner.pivot_offset = _checkmate_banner.size * 0.5
	_checkmate_banner.scale = Vector2(0.55, 0.55)
	_checkmate_banner.modulate.a = 0.0
	var tw := create_tween().set_parallel(true)
	tw.tween_property(_checkmate_banner, "scale", Vector2.ONE, 0.28).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(_checkmate_banner, "modulate:a", 1.0, 0.16)


func _haptic(duration_ms: int) -> void:
	var boosted: int = maxi(28, duration_ms * 2)
	var amp: float = clampf(float(boosted) / 80.0, 0.55, 1.0)
	Haptics.trigger(boosted, amp)


func _on_player_move_attempted(from_sq: int, to_sq: int) -> void:
	if _level_finished or _ai_thinking or _current_state == null:
		return

	var matching: Array[int] = []
	for m in _board_view.legal_moves:
		if ChessConstants.move_from(m) == from_sq and ChessConstants.move_to(m) == to_sq:
			matching.append(m)

	if matching.is_empty():
		return

	if matching.size() > 1:
		# Pawn promotion choice needed — open bottom-center promotion picker
		_pending_promo_from = from_sq
		_pending_promo_to = to_sq
		_promo_popup.open_popup()
		return

	_execute_white_move(matching[0])


func _on_promotion_chosen(promo_type: int) -> void:
	if _pending_promo_from < 0 or _pending_promo_to < 0:
		return
	var m: int = ChessConstants.pack_move(_pending_promo_from, _pending_promo_to, promo_type)
	_pending_promo_from = -1
	_pending_promo_to = -1
	_execute_white_move(m)


func _execute_white_move(m: int) -> void:
	_reset_transient_ui(false)
	# Save undo snapshot before White moves
	var snap := {
		"state": _current_state.clone(),
		"post_white_state": null,
		"moves_left": _moves_left,
		"white_move": m,
		"ai_move": 0,
	}
	_history.append(snap)

	var is_capture: bool = (_current_state.board[ChessConstants.move_to(m)] != ChessConstants.EMPTY)
	_current_state.apply_move(m)
	snap.post_white_state = _current_state.clone()
	_moves_left -= 1
	_board_view.apply_visual_move(m, _current_state.clone())
	_pop_moves_pill()

	var req_level: int = _active_level
	var black_in_check: bool = _current_state.is_in_check(ChessConstants.BLACK)
	var black_legal := _current_state.generate_legal_moves()

	# Check immediate win (Checkmate!) -> play King defeat animation, then auto-proceed to next level
	if black_in_check and black_legal.is_empty():
		_level_finished = true
		_board_view.input_enabled = false
		_update_hud()
		_moves_pill.text = "Checkmate!"
		_moves_pill.add_theme_color_override("font_color", Color("7dffb3"))
		SaveManager.mark_level_completed(_active_level)

		# Let White's mating piece finish sliding, then trigger King death VFX + celebration + win chime
		await get_tree().create_timer(0.18).timeout
		if _active_level != req_level or not _level_finished:
			return
		_sfx.play_win()
		Haptics.victory()
		_show_checkmate_banner()
		_board_view.play_checkmate_effect(_current_state.black_king_sq)

		await get_tree().create_timer(1.05).timeout
		if _active_level != req_level or not _level_finished:
			return
		_on_next_level_requested()
		return

	# Check immediate stalemate or out-of-moves failure -> greyscale scene + Undo only (no modal popup)
	if (not black_in_check and black_legal.is_empty()) or _moves_left <= 0:
		_sfx.play_fail()
		Haptics.fail()
		_board_view.shake_camera(0.045, 0.18)
		var reason: String = "Stalemate!" if black_legal.is_empty() else "Out of Moves"
		_enter_fail_state(reason)
		return

	# Sound & feel for White's move
	if black_in_check:
		_sfx.play_check()
		_haptic(24)
		_board_view.trigger_check_feedback(_current_state.black_king_sq)
	elif is_capture:
		_sfx.play_capture()
		_haptic(20)
	else:
		_sfx.play_move()
		_haptic(12)

	# Opponent's defensive move via live MateSolver
	_ai_thinking = true
	_board_view.input_enabled = false
	_update_hud()

	await get_tree().create_timer(0.22).timeout
	if _level_finished or _current_state == null or _active_level != req_level:
		return

	var reply: int = _solver.pick_opponent_response(_current_state, _moves_left)
	if reply == 0:
		_ai_thinking = false
		_board_view.input_enabled = true
		_update_hud()
		return

	var ai_cap: bool = (_current_state.board[ChessConstants.move_to(reply)] != ChessConstants.EMPTY)
	_current_state.apply_move(reply)
	snap.ai_move = reply
	_board_view.apply_visual_move(reply, _current_state.clone())

	if _current_state.is_in_check(ChessConstants.WHITE):
		_sfx.play_check()
		_haptic(20)
		_board_view.trigger_check_feedback(_current_state.white_king_sq)
	elif ai_cap:
		_sfx.play_capture()
		_haptic(14)
	else:
		_sfx.play_move()

	# Check if Black checkmated or stalemated White -> greyscale scene + Undo only
	if _current_state.generate_legal_moves().is_empty():
		_sfx.play_fail()
		Haptics.fail()
		_board_view.shake_camera(0.045, 0.18)
		var reason2: String = "Checkmated!" if _current_state.is_in_check(ChessConstants.WHITE) else "Stalemate!"
		_enter_fail_state(reason2)
		return

	_ai_thinking = false
	_board_view.input_enabled = true
	_update_hud()


func _set_bg_greyscale(enabled: bool) -> void:
	if _bg_mat == null:
		return
	if _bg_gray_tween and _bg_gray_tween.is_valid():
		_bg_gray_tween.kill()
	var target: float = 0.90 if enabled else 0.0
	var current: float = float(_bg_mat.get_shader_parameter("desaturate"))
	_bg_gray_tween = create_tween()
	_bg_gray_tween.tween_method(
		func(v: float): _bg_mat.set_shader_parameter("desaturate", v),
		current,
		target,
		0.26
	)


func _enter_fail_state(reason: String) -> void:
	_level_finished = true
	_ai_thinking = false
	_board_view.input_enabled = false
	_set_bg_greyscale(true)
	_board_view.set_greyscale(true)

	# Never hide Hint or Undo — mute Hint and highlight Undo so player can immediately undo and continue
	_bottom_bar.visible = true
	_hint_btn.visible = true
	_hint_btn.disabled = true
	_undo_btn.visible = true
	_undo_btn.disabled = _history.is_empty()
	_moves_pill.text = "%s — Tap Undo" % reason
	_moves_pill.add_theme_color_override("font_color", Color("ffb4b4"))

	if _undo_pulse_tween and _undo_pulse_tween.is_valid():
		_undo_pulse_tween.kill()
	if not _history.is_empty():
		_undo_btn.pivot_offset = _undo_btn.size * 0.5
		_undo_pulse_tween = create_tween().set_loops()
		_undo_pulse_tween.tween_property(_undo_btn, "scale", Vector2(1.10, 1.10), 0.45).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		_undo_pulse_tween.tween_property(_undo_btn, "scale", Vector2.ONE, 0.45).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func _exit_fail_state() -> void:
	if _undo_pulse_tween and _undo_pulse_tween.is_valid():
		_undo_pulse_tween.kill()
	if _undo_btn != null:
		_undo_btn.scale = Vector2.ONE
	if _hint_btn != null:
		_hint_btn.visible = true
	if _bottom_bar != null:
		_bottom_bar.visible = true
	_set_bg_greyscale(false)
	if _board_view != null:
		_board_view.set_greyscale(false)


func _on_undo_pressed() -> void:
	if _history.is_empty() or _ai_thinking:
		return
	_sfx.play_undo()
	var snap: Dictionary = _history.pop_back()
	_current_state = snap.state.clone()
	_moves_left = int(snap.moves_left)
	_level_finished = false
	_reset_transient_ui()

	var prev_from: int = -1
	var prev_to: int = -1
	if not _history.is_empty():
		var prev_snap: Dictionary = _history.back()
		var last_m: int = int(prev_snap.get("ai_move", 0))
		if last_m == 0:
			last_m = int(prev_snap.get("white_move", 0))
		if last_m != 0:
			prev_from = ChessConstants.move_from(last_m)
			prev_to = ChessConstants.move_to(last_m)

	_board_view.apply_undo_snapshot(snap, prev_from, prev_to)
	_board_view.input_enabled = true
	_update_hud()


func _restart_level() -> void:
	if _initial_state == null or _ai_thinking:
		return
	_sfx.play_ui_tap()
	_history.clear()
	_current_state = _initial_state.clone()
	_moves_left = _target_mate_n
	_level_finished = false
	_reset_transient_ui()
	_board_view.set_puzzle_state(_current_state, true)
	_board_view.input_enabled = true
	_update_hud()


func _on_hint_pressed() -> void:
	if _current_state == null or _level_finished or _ai_thinking or _moves_left <= 0:
		return

	if _hint_stage == 0:
		var best_m: int = _solver.get_hint_move(_current_state, _moves_left)
		if best_m == 0:
			_sfx.play_fail()
			_show_undo_hint_prompt()
			return
		_cached_hint_move = best_m
		_hint_stage = 1
	elif _hint_stage == 1:
		_hint_stage = 2

	_sfx.play_hint(_hint_stage)
	_haptic(10)
	_board_view.show_hint_stage(_cached_hint_move, _hint_stage)


func _show_undo_hint_prompt() -> void:
	var tw := create_tween()
	_undo_btn.pivot_offset = _undo_btn.size * 0.5
	tw.tween_property(_undo_btn, "scale", Vector2(1.18, 1.18), 0.12)
	tw.tween_property(_undo_btn, "scale", Vector2.ONE, 0.14)

	_undo_prompt_seq += 1
	var my_seq: int = _undo_prompt_seq
	_moves_pill.text = "No mate left — tap Undo"
	await get_tree().create_timer(1.6).timeout
	if _undo_prompt_seq == my_seq and not _level_finished:
		_update_hud()


func _on_next_level_requested() -> void:
	var next_lv: int = _active_level + 1
	SaveManager.set_current_level(next_lv)
	_load_level(next_lv)


func _on_menu_pressed() -> void:
	if SceneTransition.is_transitioning():
		return
	_sfx.play_ui_tap()
	_haptic(10)
	_board_view.input_enabled = false
	SceneTransition.change_scene("res://scenes/Hub.tscn", SceneTransition.Style.CHESS_GRID, Color("111822"), 0.26, 0.34)


func _on_help_pressed() -> void:
	_sfx.play_ui_tap()
	_haptic(8)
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
