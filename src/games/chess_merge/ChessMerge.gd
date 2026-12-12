extends Control

## Chess Merge (2048 Piece Climb) scene controller: 11-tier chess evolution,
## swipe/keyboard controls, Evolution Ladder HUD, combo popups, Undo, and auto-save.

const FONT_BLACK_PATH := "res://assets/fonts/Outfit-Black.ttf"
const FONT_BOLD_PATH := "res://assets/fonts/Outfit-Bold.ttf"
const FONT_MED_PATH := "res://assets/fonts/Outfit-Medium.ttf"
const MAX_UNDO_STACK: int = 20

var _font_black: Font
var _font_bold: Font
var _font_medium: Font

var _bg: ColorRect
var _bg_mat: ShaderMaterial
var _bg_gray_tween: Tween
var _root_margin: MarginContainer

var _score_lbl: Label
var _best_lbl: Label
var _score_pill: PanelContainer
var _ladder_status_lbl: Label
var _ladder_slots: Array[Dictionary] = [] # [{ "panel": PanelContainer, "icon": TextureRect, "tier": int }]
var _milestone_banner: Label
var _board_view: ChessMergeBoardView
var _fx_layer: Control

var _undo_btn: CircleIconButton
var _sound_btn: CircleIconButton
var _undo_pulse_tween: Tween
var _help_popup: HowToPlayPopup
var _sfx: SoundFX

var _board: ChessMergeBoard = ChessMergeBoard.new()
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _history: Array[Dictionary] = [] # [{ "board": ChessMergeBoard, "res": Dictionary }]
var _game_over: bool = false
var _slide_locked: bool = false
var _prev_unlocked_tier: int = 1


func _ready() -> void:
	_rng.randomize()
	_init_fonts()
	_build_ui()
	resized.connect(_apply_safe_area_margins)
	call_deferred("_apply_safe_area_margins")
	_start_or_restore_run()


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

	# Emerald Teal matte tabletop background (distinguishes Chess Merge visually while matching Pocket King)
	_bg = ColorRect.new()
	_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg_sh := Shader.new()
	bg_sh.code = """
shader_type canvas_item;
uniform vec4 base_color : source_color = vec4(0.180, 0.459, 0.412, 1.0);
uniform float desaturate : hint_range(0.0, 1.0) = 0.0;
void fragment() {
	float d = length((UV - vec2(0.5, 0.42)) * vec2(1.0, 0.85));
	float glow = exp(-d * d * 4.2) * 0.13;
	float edge_shade = smoothstep(0.38, 1.05, d) * 0.22;
	vec3 col = clamp(base_color.rgb * (1.0 - edge_shade) + vec3(glow), 0.0, 1.0);
	float lum = dot(col, vec3(0.299, 0.587, 0.114));
	COLOR = vec4(mix(col, vec3(lum * 0.82), desaturate), 1.0);
}
"""
	_bg_mat = ShaderMaterial.new()
	_bg_mat.shader = bg_sh
	_bg_mat.set_shader_parameter("base_color", ChessConstants.THEME_COLORS[1])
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
	root_vbox.add_theme_constant_override("separation", 14)
	_root_margin.add_child(root_vbox)

	# --- TOP NAVIGATION BAR + FULL-WIDTH HEADER ---
	var top_bar := VBoxContainer.new()
	top_bar.add_theme_constant_override("separation", 8)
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
	restart_btn.pressed.connect(_restart_run)
	right_tools.add_child(restart_btn)

	_sound_btn = CircleIconButton.new()
	_sound_btn.custom_minimum_size = Vector2(104, 104)
	_sound_btn.icon_kind = CircleIconButton.IconKind.SOUND_ON if SaveManager.sound_enabled else CircleIconButton.IconKind.SOUND_OFF
	_sound_btn.circle_mode = false
	_sound_btn.pressed.connect(_toggle_sound)
	right_tools.add_child(_sound_btn)

	var title_box := VBoxContainer.new()
	title_box.add_theme_constant_override("separation", 10)
	top_bar.add_child(title_box)

	var title_lbl := Label.new()
	title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_lbl.text = "Chess Merge"
	title_lbl.add_theme_font_size_override("font_size", 70)
	title_lbl.add_theme_color_override("font_color", Color.WHITE)
	title_lbl.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.28))
	title_lbl.add_theme_constant_override("shadow_offset_y", 6)
	_apply_font(title_lbl, _font_black)
	title_box.add_child(title_lbl)

	var scores_row := HBoxContainer.new()
	scores_row.alignment = BoxContainer.ALIGNMENT_CENTER
	scores_row.add_theme_constant_override("separation", 18)
	title_box.add_child(scores_row)

	var score_res := _make_stat_pill("SCORE", "0")
	_score_pill = score_res.panel
	_score_lbl = score_res.val_lbl
	scores_row.add_child(_score_pill)

	var best_res := _make_stat_pill("BEST", str(SaveManager.chess_merge_best_score))
	_best_lbl = best_res.val_lbl
	scores_row.add_child(best_res.panel)

	# --- EVOLUTION LADDER STRIP ---
	root_vbox.add_child(_build_evolution_ladder())

	# --- 3D BOARD AREA ---
	var board_holder := Control.new()
	board_holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_vbox.add_child(board_holder)

	_board_view = ChessMergeBoardView.new()
	_board_view.set_anchors_preset(Control.PRESET_FULL_RECT)
	_board_view.swipe_requested.connect(_on_swipe_requested)
	board_holder.add_child(_board_view)

	_fx_layer = Control.new()
	_fx_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fx_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	board_holder.add_child(_fx_layer)

	_milestone_banner = Label.new()
	_milestone_banner.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_milestone_banner.offset_top = 18
	_milestone_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_milestone_banner.add_theme_font_size_override("font_size", 52)
	_milestone_banner.add_theme_color_override("font_color", Color("ffe074"))
	_milestone_banner.add_theme_color_override("font_outline_color", Color(0.14, 0.08, 0.02, 0.88))
	_milestone_banner.add_theme_constant_override("outline_size", 9)
	_milestone_banner.visible = false
	_milestone_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_apply_font(_milestone_banner, _font_black)
	board_holder.add_child(_milestone_banner)

	# --- BOTTOM CONTROLS ---
	var bottom_bar := HBoxContainer.new()
	bottom_bar.custom_minimum_size = Vector2(0, 204)
	bottom_bar.alignment = BoxContainer.ALIGNMENT_CENTER
	root_vbox.add_child(bottom_bar)

	_undo_btn = CircleIconButton.new()
	_undo_btn.icon_kind = CircleIconButton.IconKind.UNDO
	_undo_btn.circle_mode = true
	_undo_btn.pressed.connect(_on_undo_pressed)
	bottom_bar.add_child(_undo_btn)

	# --- HELP MODAL ---
	_help_popup = HowToPlayPopup.new()
	_help_popup.set_rules("Chess Merge", [
		["1", "Swipe to Slide", "Swipe any direction (or use arrow keys) to slide pieces."],
		["2", "Climb 11 Ranks", "Merge identical pieces from Pawn (2) to Emperor King (2048)."],
		["3", "Auto-Save & Undo", "Your score and active board save automatically on every swipe."],
	], "2048 PIECE CLIMB")
	add_child(_help_popup)


func _make_stat_pill(caption: String, val_txt: String) -> Dictionary:
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.0, 0.0, 0.0, 0.24)
	sb.border_color = Color(1.0, 1.0, 1.0, 0.16)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(24)
	sb.content_margin_left = 26
	sb.content_margin_right = 26
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	panel.add_theme_stylebox_override("panel", sb)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 12)
	panel.add_child(hbox)

	var cap_lbl := Label.new()
	cap_lbl.text = caption
	cap_lbl.add_theme_font_size_override("font_size", 24)
	cap_lbl.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0, 0.72))
	_apply_font(cap_lbl, _font_bold)
	hbox.add_child(cap_lbl)

	var val_lbl := Label.new()
	val_lbl.text = val_txt
	val_lbl.add_theme_font_size_override("font_size", 32)
	val_lbl.add_theme_color_override("font_color", Color.WHITE)
	_apply_font(val_lbl, _font_black)
	hbox.add_child(val_lbl)

	return { "panel": panel, "val_lbl": val_lbl }


func _build_evolution_ladder() -> Control:
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.0, 0.0, 0.0, 0.22)
	sb.border_color = Color(1.0, 1.0, 1.0, 0.14)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(24)
	sb.content_margin_left = 18
	sb.content_margin_right = 18
	sb.content_margin_top = 12
	sb.content_margin_bottom = 12
	panel.add_theme_stylebox_override("panel", sb)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)

	_ladder_status_lbl = Label.new()
	_ladder_status_lbl.text = "Highest Rank: Pawn (2)"
	_ladder_status_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_ladder_status_lbl.add_theme_font_size_override("font_size", 26)
	_ladder_status_lbl.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0, 0.90))
	_apply_font(_ladder_status_lbl, _font_bold)
	vbox.add_child(_ladder_status_lbl)

	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 6)
	vbox.add_child(row)

	_ladder_slots.clear()
	for tier in range(1, ChessMergeBoard.MAX_TIER + 1):
		var slot_p := PanelContainer.new()
		slot_p.custom_minimum_size = Vector2(82, 82)
		slot_p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var ssb := StyleBoxFlat.new()
		ssb.bg_color = Color(1.0, 1.0, 1.0, 0.08)
		ssb.set_corner_radius_all(16)
		ssb.set_content_margin_all(4)
		slot_p.add_theme_stylebox_override("panel", ssb)
		row.add_child(slot_p)

		var icon := TextureRect.new()
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		var path := ChessConstants.piece_texture_path(ChessMergeBoard.tier_piece_code(tier))
		if ResourceLoader.exists(path):
			icon.texture = load(path)
		slot_p.add_child(icon)

		_ladder_slots.append({ "panel": slot_p, "icon": icon, "tier": tier })

	return panel


func _start_or_restore_run() -> void:
	_history.clear()
	_game_over = false
	_slide_locked = false
	_exit_fail_state()

	var saved := SaveManager.chess_merge_active_run
	if saved is Dictionary and saved.has("cells"):
		_board = ChessMergeBoard.deserialize(saved)
		if not _board.has_legal_moves():
			_board.reset(_rng)
	else:
		_board.reset(_rng)

	_prev_unlocked_tier = _board.best_tile_tier
	_board_view.set_board(_board.clone(), true)
	_board_view.input_enabled = true
	_update_hud()


func _on_swipe_requested(dir: Vector2i) -> void:
	if _game_over or _slide_locked:
		return

	var snap_board := _board.clone()
	var res := _board.slide(dir, _rng)
	if not bool(res.get("changed", false)):
		return

	_history.append({ "board": snap_board, "res": res })
	if _history.size() > MAX_UNDO_STACK:
		_history.pop_front()

	_slide_locked = true
	_board_view.apply_slide_result(res, _board.clone())
	SaveManager.update_chess_merge_run(_board.score, _board.best_tile_tier, _board.serialize())
	_update_hud()

	var merges: Array = res.get("merges", [])
	var combo_count: int = int(res.get("combo_count", 0))
	var max_merged: int = int(res.get("max_merged_tier", 1))
	if merges.is_empty():
		_sfx.play_move()
		if SaveManager.sound_enabled:
			Input.vibrate_handheld(8)
	else:
		_sfx.play_merge(max_merged, combo_count)
		if SaveManager.sound_enabled:
			Input.vibrate_handheld(22 if max_merged >= 6 else 14)
		_pop_score_pill()
		for mg in merges:
			_spawn_score_popup(int(mg.sq), "+%d" % int(mg.points), ChessMergeBoard.tier_glow_color(int(mg.new_tier)))
		if combo_count >= 2:
			_spawn_score_popup(int(merges[merges.size() - 1].sq), "COMBO x%d!" % combo_count, Color("ffe074"), -46.0)

	var milestone: int = int(res.get("milestone_tier", 0))
	if milestone == 6:
		_sfx.play_win()
		_show_milestone("WHITE KING! (64)")
	elif milestone == ChessMergeBoard.MAX_TIER:
		_sfx.play_win()
		_show_milestone("EMPEROR KING! (2048)")

	if bool(res.get("game_over", false)):
		await get_tree().create_timer(0.24).timeout
		_slide_locked = false
		_enter_fail_state()
		return

	await get_tree().create_timer(0.14).timeout
	_slide_locked = false


func _on_undo_pressed() -> void:
	if _history.is_empty() or _slide_locked:
		return
	_sfx.play_undo()
	var item: Dictionary = _history.pop_back()
	_board = item.board.clone()
	_game_over = false
	_exit_fail_state()
	_board_view.apply_undo_result(_board.clone(), item.res)
	_board_view.input_enabled = true
	SaveManager.update_chess_merge_run(_board.score, _board.best_tile_tier, _board.serialize())
	_update_hud()


func _restart_run() -> void:
	if _slide_locked:
		return
	_sfx.play_ui_tap()
	_history.clear()
	_game_over = false
	_exit_fail_state()
	_board.reset(_rng)
	_prev_unlocked_tier = _board.best_tile_tier
	SaveManager.update_chess_merge_run(_board.score, _board.best_tile_tier, _board.serialize())
	_board_view.set_board(_board.clone(), true)
	_board_view.input_enabled = true
	_update_hud()


func _update_hud() -> void:
	_score_lbl.text = str(_board.score)
	_best_lbl.text = str(maxi(_board.score, SaveManager.chess_merge_best_score))
	_undo_btn.disabled = _history.is_empty()

	var tier_name: String = ChessMergeBoard.tier_name(_board.best_tile_tier)
	var tier_val: int = ChessMergeBoard.tier_value(_board.best_tile_tier)
	if _game_over:
		_ladder_status_lbl.text = "No Moves Left  —  Tap Undo or Restart"
		_ladder_status_lbl.add_theme_color_override("font_color", Color("ffb4b4"))
	else:
		_ladder_status_lbl.text = "Highest Rank: %s (%d)" % [tier_name, tier_val]
		_ladder_status_lbl.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0, 0.92))

	for slot in _ladder_slots:
		var t: int = int(slot.tier)
		var p: PanelContainer = slot.panel
		var ic: TextureRect = slot.icon
		var unlocked: bool = t <= _board.best_tile_tier
		ic.modulate = Color.WHITE if unlocked else Color(1.0, 1.0, 1.0, 0.24)
		var sb: StyleBoxFlat = p.get_theme_stylebox("panel")
		if t == _board.best_tile_tier:
			var g: Color = ChessMergeBoard.tier_glow_color(t)
			sb.bg_color = Color(g.r, g.g, g.b, 0.34) if g.a > 0.0 else Color(1.0, 1.0, 1.0, 0.24)
			if _board.best_tile_tier > _prev_unlocked_tier:
				p.pivot_offset = p.size * 0.5
				var ptw := create_tween()
				ptw.tween_property(p, "scale", Vector2(1.22, 1.22), 0.12)
				ptw.tween_property(p, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		elif unlocked:
			sb.bg_color = Color(1.0, 1.0, 1.0, 0.16)
		else:
			sb.bg_color = Color(1.0, 1.0, 1.0, 0.05)

	_prev_unlocked_tier = _board.best_tile_tier


func _pop_score_pill() -> void:
	if _score_pill == null:
		return
	_score_pill.pivot_offset = _score_pill.size * 0.5
	var tw := create_tween()
	tw.tween_property(_score_pill, "scale", Vector2(1.12, 1.12), 0.07)
	tw.tween_property(_score_pill, "scale", Vector2.ONE, 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _spawn_score_popup(sq: int, txt: String, col: Color, y_offset: float = 0.0) -> void:
	var gpos := _board_view.get_square_global_pos(sq)
	if gpos == Vector2.ZERO:
		return
	var local_pos := _fx_layer.get_global_transform_with_canvas().affine_inverse() * gpos

	var lbl := Label.new()
	lbl.text = txt
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.custom_minimum_size = Vector2(160, 0)
	lbl.add_theme_font_size_override("font_size", 36)
	lbl.add_theme_color_override("font_color", col if col.a > 0.0 else Color("ffe074"))
	lbl.add_theme_color_override("font_outline_color", Color(0.08, 0.10, 0.14, 0.90))
	lbl.add_theme_constant_override("outline_size", 7)
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_apply_font(lbl, _font_black)
	_fx_layer.add_child(lbl)

	lbl.position = local_pos + Vector2(-80.0, -48.0 + y_offset)
	lbl.scale = Vector2(0.75, 0.75)
	var tw := lbl.create_tween().set_parallel(true)
	tw.tween_property(lbl, "position:y", lbl.position.y - 68.0, 0.55).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(lbl, "scale", Vector2(1.08, 1.08), 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(lbl, "modulate:a", 0.0, 0.28).set_delay(0.30)
	tw.chain().tween_callback(lbl.queue_free)


func _show_milestone(txt: String) -> void:
	if _milestone_banner == null:
		return
	_milestone_banner.text = txt
	_milestone_banner.visible = true
	_milestone_banner.pivot_offset = _milestone_banner.size * 0.5
	_milestone_banner.scale = Vector2(0.65, 0.65)
	_milestone_banner.modulate.a = 0.0

	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(_milestone_banner, "scale", Vector2.ONE, 0.26).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(_milestone_banner, "modulate:a", 1.0, 0.16)
	tw.chain().tween_interval(1.3)
	tw.chain().tween_property(_milestone_banner, "modulate:a", 0.0, 0.25)
	tw.chain().tween_callback(func(): _milestone_banner.visible = false)


func _enter_fail_state() -> void:
	_game_over = true
	_board_view.input_enabled = false
	_sfx.play_fail()
	_set_bg_greyscale(true)
	_board_view.set_greyscale(true)
	_update_hud()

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
	_set_bg_greyscale(false)
	if _board_view != null:
		_board_view.set_greyscale(false)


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
