extends Control

## Root scene controller orchestrating gameplay, live MateSolver defense,
## undo stack, hints, promotion, endless progression, and portrait HUD.

var _bg: ColorRect
var _level_lbl: Label
var _mate_lbl: Label
var _moves_pill: Label
var _loading_lbl: Label

var _board_view: BoardView
var _hint_btn: CircleIconButton
var _undo_btn: CircleIconButton
var _sound_btn: CircleIconButton

var _promo_popup: PromotionPopup
var _win_fail_banner: WinFailBanner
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
	_build_ui()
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
	add_child(_bg)

	_sfx = SoundFX.new()
	add_child(_sfx)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 40)
	margin.add_theme_constant_override("margin_right", 40)
	margin.add_theme_constant_override("margin_top", 48)
	margin.add_theme_constant_override("margin_bottom", 64)
	add_child(margin)

	var root_vbox := VBoxContainer.new()
	root_vbox.add_theme_constant_override("separation", 12)
	margin.add_child(root_vbox)

	# --- TOP BAR (Title centered cleanly; Restart & Sound pinned top-right) ---
	var top_bar := Control.new()
	top_bar.custom_minimum_size = Vector2(0, 196)
	root_vbox.add_child(top_bar)

	var title_box := VBoxContainer.new()
	title_box.set_anchors_preset(Control.PRESET_TOP_WIDE)
	title_box.offset_left = 236
	title_box.offset_right = -236
	title_box.add_theme_constant_override("separation", 4)
	top_bar.add_child(title_box)

	_level_lbl = Label.new()
	_level_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_level_lbl.text = "Level 1"
	_level_lbl.add_theme_font_size_override("font_size", 34)
	_level_lbl.add_theme_color_override("font_color", Color(1, 1, 1, 0.84))
	_level_lbl.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.25))
	_level_lbl.add_theme_constant_override("shadow_offset_y", 2)
	title_box.add_child(_level_lbl)

	_mate_lbl = Label.new()
	_mate_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_mate_lbl.text = "Mate in 1"
	_mate_lbl.add_theme_font_size_override("font_size", 74)
	_mate_lbl.add_theme_color_override("font_color", Color.WHITE)
	_mate_lbl.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.30))
	_mate_lbl.add_theme_constant_override("shadow_offset_y", 5)
	_mate_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.20))
	_mate_lbl.add_theme_constant_override("outline_size", 5)
	title_box.add_child(_mate_lbl)

	var pill_center := CenterContainer.new()
	title_box.add_child(pill_center)

	var pill_panel := PanelContainer.new()
	var pill_sb := StyleBoxFlat.new()
	pill_sb.bg_color = Color(0, 0, 0, 0.24)
	pill_sb.border_color = Color(1, 1, 1, 0.16)
	pill_sb.set_border_width_all(2)
	pill_sb.set_corner_radius_all(22)
	pill_sb.set_content_margin_all(8)
	pill_sb.content_margin_left = 26
	pill_sb.content_margin_right = 26
	pill_panel.add_theme_stylebox_override("panel", pill_sb)
	pill_center.add_child(pill_panel)

	_moves_pill = Label.new()
	_moves_pill.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_moves_pill.text = "Moves left: 1"
	_moves_pill.add_theme_font_size_override("font_size", 28)
	_moves_pill.add_theme_color_override("font_color", Color(1, 1, 1, 0.94))
	pill_panel.add_child(_moves_pill)

	var right_tools := HBoxContainer.new()
	right_tools.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	right_tools.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	right_tools.offset_top = 8
	right_tools.add_theme_constant_override("separation", 12)
	top_bar.add_child(right_tools)

	var restart_btn := CircleIconButton.new()
	restart_btn.icon_kind = CircleIconButton.IconKind.RESTART
	restart_btn.circle_mode = false
	restart_btn.pressed.connect(_restart_level)
	right_tools.add_child(restart_btn)

	_sound_btn = CircleIconButton.new()
	_sound_btn.icon_kind = CircleIconButton.IconKind.SOUND_ON if SaveManager.sound_enabled else CircleIconButton.IconKind.SOUND_OFF
	_sound_btn.circle_mode = false
	_sound_btn.pressed.connect(_toggle_sound)
	right_tools.add_child(_sound_btn)

	# --- BOARD AREA ---
	var board_holder := Control.new()
	board_holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_vbox.add_child(board_holder)

	_board_view = BoardView.new()
	_board_view.set_anchors_preset(Control.PRESET_FULL_RECT)
	_board_view.move_attempted.connect(_on_player_move_attempted)
	board_holder.add_child(_board_view)

	_loading_lbl = Label.new()
	_loading_lbl.set_anchors_preset(Control.PRESET_CENTER)
	_loading_lbl.text = "Preparing Puzzle..."
	_loading_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_loading_lbl.add_theme_font_size_override("font_size", 36)
	_loading_lbl.add_theme_color_override("font_color", Color(1, 1, 1, 0.85))
	_loading_lbl.visible = false
	board_holder.add_child(_loading_lbl)

	# --- BOTTOM CONTROLS ---
	var bottom_bar := HBoxContainer.new()
	bottom_bar.alignment = BoxContainer.ALIGNMENT_CENTER
	bottom_bar.add_theme_constant_override("separation", 64)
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

	# --- MODALS ---
	_promo_popup = PromotionPopup.new()
	_promo_popup.piece_chosen.connect(_on_promotion_chosen)
	_promo_popup.cancelled.connect(func():
		_pending_promo_from = -1
		_pending_promo_to = -1
	)
	add_child(_promo_popup)

	_win_fail_banner = WinFailBanner.new()
	_win_fail_banner.next_level_requested.connect(_on_next_level_requested)
	_win_fail_banner.undo_requested.connect(_on_undo_pressed)
	_win_fail_banner.restart_requested.connect(_restart_level)
	add_child(_win_fail_banner)


func _load_level(level_num: int) -> void:
	_active_level = maxi(1, level_num)
	_level_finished = false
	_ai_thinking = false
	_hint_stage = 0
	_cached_hint_move = 0
	_undo_prompt_seq += 1
	_history.clear()
	_win_fail_banner.visible = false
	_promo_popup.visible = false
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
	_hint_stage = 0
	_cached_hint_move = 0

	_tween_bg_color(ChessConstants.THEME_COLORS[int(data.theme_index)])
	_board_view.set_puzzle_state(_current_state, true)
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
	_moves_pill.add_theme_color_override("font_color", Color(1, 1, 1, 0.94))
	_undo_btn.disabled = _history.is_empty() or _ai_thinking or _level_finished
	_hint_btn.disabled = _level_finished or _ai_thinking or _current_state == null or _moves_left <= 0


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
		# Pawn promotion choice needed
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
	_hint_stage = 0
	_cached_hint_move = 0
	_undo_prompt_seq += 1
	# Save undo snapshot before White moves
	_history.append({
		"state": _current_state.clone(),
		"moves_left": _moves_left,
	})

	var is_capture: bool = (_current_state.board[ChessConstants.move_to(m)] != ChessConstants.EMPTY)
	_current_state.apply_move(m)
	_moves_left -= 1
	_board_view.apply_visual_move(m, _current_state.clone())

	var req_level: int = _active_level
	var black_in_check: bool = _current_state.is_in_check(ChessConstants.BLACK)
	var black_legal := _current_state.generate_legal_moves()

	# Check immediate win (Checkmate!) -> brief celebration, then auto-proceed to next level
	if black_in_check and black_legal.is_empty():
		_sfx.play_win()
		_level_finished = true
		_board_view.input_enabled = false
		_update_hud()
		_moves_pill.text = "Checkmate!"
		_moves_pill.add_theme_color_override("font_color", Color("7dffb3"))
		SaveManager.mark_level_completed(_active_level)
		await get_tree().create_timer(0.95).timeout
		if _active_level != req_level or not _level_finished:
			return
		_on_next_level_requested()
		return

	# Check immediate stalemate or out-of-moves failure
	if (not black_in_check and black_legal.is_empty()) or _moves_left <= 0:
		_sfx.play_fail()
		_level_finished = true
		_board_view.input_enabled = false
		_update_hud()
		var reason: String = "Stalemate!" if black_legal.is_empty() else "Out of Moves"
		await get_tree().create_timer(0.25).timeout
		if _active_level != req_level or not _level_finished:
			return
		_win_fail_banner.show_fail(reason, not _history.is_empty())
		return

	# Sound for White's move
	if black_in_check:
		_sfx.play_check()
	elif is_capture:
		_sfx.play_capture()
	else:
		_sfx.play_move()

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
	_board_view.apply_visual_move(reply, _current_state.clone())

	if _current_state.is_in_check(ChessConstants.WHITE):
		_sfx.play_check()
	elif ai_cap:
		_sfx.play_capture()
	else:
		_sfx.play_move()

	# Check if Black checkmated or stalemated White
	if _current_state.generate_legal_moves().is_empty():
		_sfx.play_fail()
		_level_finished = true
		_ai_thinking = false
		_board_view.input_enabled = false
		_update_hud()
		var reason2: String = "Checkmated!" if _current_state.is_in_check(ChessConstants.WHITE) else "Stalemate!"
		await get_tree().create_timer(0.25).timeout
		if _active_level != req_level or not _level_finished:
			return
		_win_fail_banner.show_fail(reason2, not _history.is_empty())
		return

	_ai_thinking = false
	_board_view.input_enabled = true
	_update_hud()


func _on_undo_pressed() -> void:
	if _history.is_empty() or _ai_thinking:
		return
	var snap: Dictionary = _history.pop_back()
	_current_state = snap.state.clone()
	_moves_left = int(snap.moves_left)
	_level_finished = false
	_hint_stage = 0
	_cached_hint_move = 0
	_undo_prompt_seq += 1
	_win_fail_banner.visible = false
	_board_view.set_puzzle_state(_current_state, true)
	_board_view.input_enabled = true
	_update_hud()


func _restart_level() -> void:
	if _initial_state == null or _ai_thinking:
		return
	_history.clear()
	_current_state = _initial_state.clone()
	_moves_left = _target_mate_n
	_level_finished = false
	_hint_stage = 0
	_cached_hint_move = 0
	_undo_prompt_seq += 1
	_win_fail_banner.visible = false
	_board_view.set_puzzle_state(_current_state, true)
	_board_view.input_enabled = true
	_update_hud()


func _on_hint_pressed() -> void:
	if _current_state == null or _level_finished or _ai_thinking or _moves_left <= 0:
		return

	if _hint_stage == 0:
		var best_m: int = _solver.get_hint_move(_current_state, _moves_left)
		if best_m == 0:
			_show_undo_hint_prompt()
			return
		_cached_hint_move = best_m
		_hint_stage = 1
	elif _hint_stage == 1:
		_hint_stage = 2

	_board_view.show_hint_stage(_cached_hint_move, _hint_stage)

	var tw := create_tween()
	_hint_btn.pivot_offset = _hint_btn.size * 0.5
	tw.tween_property(_hint_btn, "scale", Vector2(1.10, 1.10), 0.08)
	tw.tween_property(_hint_btn, "scale", Vector2.ONE, 0.10)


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


func _toggle_sound() -> void:
	SaveManager.sound_enabled = not SaveManager.sound_enabled
	SaveManager.save_progress()
	_sound_btn.icon_kind = CircleIconButton.IconKind.SOUND_ON if SaveManager.sound_enabled else CircleIconButton.IconKind.SOUND_OFF
	_sound_btn.queue_redraw()
