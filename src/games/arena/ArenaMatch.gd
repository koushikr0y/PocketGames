@warning_ignore("integer_division")
extends Control

## Live Arena 8x8 Match controller:
## 1v1 Standard Chess with 10-minute chess clocks, board flip for Black,
## quick-chat reactions, Draw offers, Resign confirm, in-place Rematch & New Opponent.

const FONT_BLACK_PATH := "res://assets/fonts/Outfit-Black.ttf"
const FONT_BOLD_PATH := "res://assets/fonts/Outfit-Bold.ttf"
const FONT_MED_PATH := "res://assets/fonts/Outfit-Medium.ttf"

var _font_black: Font
var _font_bold: Font
var _font_medium: Font

var _bg: ColorRect
var _root_margin: MarginContainer
var _sound_btn: CircleIconButton
var _help_popup: HowToPlayPopup
var _promo_popup: PromotionPopup
var _sfx: SoundFX

# Opponent & Your strip widgets
var _opp_strip_face: PanelContainer
var _opp_avatar_panel: PanelContainer
var _opp_initial_lbl: Label
var _opp_name_lbl: Label
var _opp_think_lbl: Label
var _opp_clock_lbl: Label
var _opp_clock_panel: PanelContainer
var _opp_caps_box: HBoxContainer
var _opp_bubble: PanelContainer
var _opp_bubble_lbl: Label
var _opp_bubble_tw: Tween

var _you_strip_face: PanelContainer
var _you_avatar_tex: TextureRect
var _you_name_lbl: Label
var _you_clock_lbl: Label
var _you_clock_panel: PanelContainer
var _you_caps_box: HBoxContainer
var _you_bubble: PanelContainer
var _you_bubble_lbl: Label
var _you_bubble_tw: Tween

var _board_view: ArenaBoardView
var _react_btn: Button
var _draw_btn: Button
var _resign_btn: Button
var _react_picker: PanelContainer
var _toast_pill: PanelContainer
var _toast_lbl: Label
var _toast_tw: Tween

# Post-match summary modal & in-place matchmaking overlay
var _result_modal: Control
var _res_title_lbl: Label
var _res_reason_lbl: Label
var _res_status_lbl: Label
var _rematch_btn: Button
var _mm_overlay: ArenaMatchmakingOverlay

var _rules: ArenaChessRules
var _player_color: int = ChessConstants.WHITE
var _opp_color: int = ChessConstants.BLACK
var _opponent: Dictionary = {}
var _time_minutes: int = 10
var _you_clock_sec: float = 600.0
var _opp_clock_sec: float = 600.0
var _match_active: bool = true
var _match_session_id: int = 0
var _resign_armed: bool = false
var _draw_cooldown: float = 0.0

var _pending_promo_from: int = -1
var _pending_promo_to: int = -1

var _opp_task_id: int = -1
var _opp_wait_timer: float = 0.0
var _opp_target_think: float = 0.0
var _opp_result_ready: bool = false
var _opp_chosen_result: Dictionary = {}
var _opp_mutex: Mutex = Mutex.new()
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	_init_fonts()
	_load_match_config()
	_build_ui()
	resized.connect(_apply_safe_area_margins)
	call_deferred("_apply_safe_area_margins")
	_start_match()


func _exit_tree() -> void:
	if _opp_task_id != -1:
		WorkerThreadPool.wait_for_task_completion(_opp_task_id)
		_opp_task_id = -1


func _process(delta: float) -> void:
	if not _match_active or _rules == null:
		return
	if _draw_cooldown > 0.0:
		_draw_cooldown = maxf(0.0, _draw_cooldown - delta)

	if _rules.state.turn == _player_color:
		_you_clock_sec = maxf(0.0, _you_clock_sec - delta)
		_refresh_clock_labels()
		if _you_clock_sec <= 0.0:
			_finish_match("loss", "Out of Time")
	else:
		_opp_clock_sec = maxf(0.0, _opp_clock_sec - delta)
		_refresh_clock_labels()
		if _opp_clock_sec <= 0.0:
			_finish_match("win", "Opponent Flagged")
			return

		_opp_wait_timer += delta
		_opp_mutex.lock()
		var ready_now: bool = _opp_result_ready
		var res_copy: Dictionary = _opp_chosen_result.duplicate() if ready_now else {}
		_opp_mutex.unlock()
		if ready_now and _opp_wait_timer >= _opp_target_think:
			_apply_opponent_move(res_copy)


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


func _load_match_config() -> void:
	var cfg: Dictionary = SaveManager.arena_pending_match
	if cfg.is_empty():
		_player_color = ChessConstants.WHITE
		_time_minutes = 10
		_opponent = ArenaMatchEngine.generate_matched_opponent(SaveManager.arena_skill)
	else:
		_player_color = int(cfg.get("player_color", ChessConstants.WHITE))
		_time_minutes = int(cfg.get("time_minutes", 10))
		var raw_opp: Variant = cfg.get("opponent", {})
		_opponent = raw_opp.duplicate() if (raw_opp is Dictionary and not raw_opp.is_empty()) else ArenaMatchEngine.generate_matched_opponent(SaveManager.arena_skill)
	_opp_color = 1 - _player_color


func _build_ui() -> void:
	_sfx = SoundFX.new()
	add_child(_sfx)
	_sfx.set_sound_enabled(SaveManager.sound_enabled)

	_bg = ColorRect.new()
	_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bg.material = Board3DAssets.create_matte_felt_material(ChessConstants.THEME_COLORS[0])
	add_child(_bg)

	_root_margin = MarginContainer.new()
	_root_margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root_margin.add_theme_constant_override("margin_left", 24)
	_root_margin.add_theme_constant_override("margin_right", 24)
	_root_margin.add_theme_constant_override("margin_top", 72)
	_root_margin.add_theme_constant_override("margin_bottom", 46)
	add_child(_root_margin)

	var main_vbox := VBoxContainer.new()
	main_vbox.add_theme_constant_override("separation", 10)
	_root_margin.add_child(main_vbox)

	# --- TOP BAR ---
	var nav_row := HBoxContainer.new()
	nav_row.alignment = BoxContainer.ALIGNMENT_CENTER
	main_vbox.add_child(nav_row)

	var back_btn := CircleIconButton.new()
	back_btn.custom_minimum_size = Vector2(96, 96)
	back_btn.icon_kind = CircleIconButton.IconKind.GRID
	back_btn.circle_mode = false
	back_btn.pressed.connect(_on_back_pressed)
	nav_row.add_child(back_btn)

	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nav_row.add_child(sp)

	var right_tools := HBoxContainer.new()
	right_tools.add_theme_constant_override("separation", 10)
	nav_row.add_child(right_tools)

	var help_btn := CircleIconButton.new()
	help_btn.custom_minimum_size = Vector2(96, 96)
	help_btn.icon_kind = CircleIconButton.IconKind.HELP
	help_btn.circle_mode = false
	help_btn.pressed.connect(func(): _sfx.play_ui_tap(); _help_popup.show_modal())
	right_tools.add_child(help_btn)

	_sound_btn = CircleIconButton.new()
	_sound_btn.custom_minimum_size = Vector2(96, 96)
	_sound_btn.icon_kind = CircleIconButton.IconKind.SOUND_ON if SaveManager.sound_enabled else CircleIconButton.IconKind.SOUND_OFF
	_sound_btn.circle_mode = false
	_sound_btn.pressed.connect(_toggle_sound)
	right_tools.add_child(_sound_btn)

	# --- OPPONENT STRIP ---
	var opp_strip := _build_player_strip(true)
	main_vbox.add_child(opp_strip)

	# --- 3D 8x8 BOARD ---
	var board_holder := Control.new()
	board_holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main_vbox.add_child(board_holder)

	_board_view = ArenaBoardView.new()
	_board_view.set_anchors_preset(Control.PRESET_FULL_RECT)
	_board_view.move_attempted.connect(_on_player_move_attempted)
	board_holder.add_child(_board_view)

	# Quick-chat bubbles anchored cleanly over top/bottom edges of board
	_opp_bubble = _make_speech_bubble()
	_opp_bubble.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_opp_bubble.offset_left = -360
	_opp_bubble.offset_right = -20
	_opp_bubble.offset_top = 12
	_opp_bubble.offset_bottom = 80
	board_holder.add_child(_opp_bubble)

	_you_bubble = _make_speech_bubble()
	_you_bubble.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_you_bubble.offset_left = -360
	_you_bubble.offset_right = -20
	_you_bubble.offset_top = -80
	_you_bubble.offset_bottom = -12
	board_holder.add_child(_you_bubble)

	# --- YOUR PLAYER STRIP ---
	var you_strip := _build_player_strip(false)
	main_vbox.add_child(you_strip)

	# --- BOTTOM MATCH CONTROLS (React • Offer Draw • Resign) ---
	var ctrl_row := HBoxContainer.new()
	ctrl_row.add_theme_constant_override("separation", 16)
	ctrl_row.custom_minimum_size = Vector2(0, 96)
	main_vbox.add_child(ctrl_row)

	_react_btn = _make_action_btn("Chat", TabletopUITheme.OBSIDIAN_FACE, Color.WHITE, TabletopUITheme.OBSIDIAN_LIP)
	_react_btn.pressed.connect(_toggle_react_picker)
	ctrl_row.add_child(_react_btn)

	_draw_btn = _make_action_btn("Offer Draw", Color("2d3748"), Color.WHITE, Color("141a24"))
	_draw_btn.pressed.connect(_on_draw_offered)
	ctrl_row.add_child(_draw_btn)

	_resign_btn = _make_action_btn("Resign", Color("991b1b"), Color("fecaca"), Color("450a0a"))
	_resign_btn.pressed.connect(_on_resign_pressed)
	ctrl_row.add_child(_resign_btn)

	_build_react_picker()
	_build_toast_pill()
	_build_result_modal()

	_promo_popup = PromotionPopup.new()
	_promo_popup.piece_chosen.connect(_on_promotion_chosen)
	_promo_popup.cancelled.connect(func():
		_pending_promo_from = -1
		_pending_promo_to = -1
	)
	add_child(_promo_popup)

	_help_popup = HowToPlayPopup.new()
	_help_popup.set_rules(
		"1v1 Live Chess Rules",
		[
			["1", "8×8 Standard Chess", "Full 8×8 board with Bishops, Castling, En Passant, and a 10:00 clock per player."],
			["2", "Pawn Promotion", "Reach the far back rank to promote into Queen, Rook, Bishop, or Knight."],
			["3", "Live 1v1 Play", "Use Chat, Offer Draw, or Resign anytime during your match."],
		],
		"LIVE 8×8"
	)
	add_child(_help_popup)

	_mm_overlay = ArenaMatchmakingOverlay.new()
	_mm_overlay.match_ready.connect(_on_new_match_ready)
	_mm_overlay.cancelled.connect(func():
		if not _match_active and _result_modal != null:
			_result_modal.visible = true
	)
	add_child(_mm_overlay)


func _build_player_strip(is_opp: bool) -> PanelContainer:
	var strip := PanelContainer.new()
	var styles := TabletopUITheme.make_3d_panel_style(
		TabletopUITheme.OBSIDIAN_FACE,
		TabletopUITheme.OBSIDIAN_LIP,
		26,
		6,
		Color(1, 1, 1, 0.14)
	)
	strip.add_theme_stylebox_override("panel", styles.lip)

	var face := PanelContainer.new()
	var fsb: StyleBoxFlat = styles.face
	fsb.content_margin_left = 18
	fsb.content_margin_right = 18
	fsb.content_margin_top = 12
	fsb.content_margin_bottom = 12
	face.add_theme_stylebox_override("panel", fsb)
	strip.add_child(face)

	if is_opp:
		_opp_strip_face = face
	else:
		_you_strip_face = face

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 14)
	hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	face.add_child(hbox)

	var av_panel := PanelContainer.new()
	av_panel.custom_minimum_size = Vector2(76, 76)
	hbox.add_child(av_panel)

	if is_opp:
		_opp_avatar_panel = av_panel
		var asb := StyleBoxFlat.new()
		asb.bg_color = Color(str(_opponent.get("avatar_hex", "3b82f6")))
		asb.set_corner_radius_all(20)
		av_panel.add_theme_stylebox_override("panel", asb)
		_opp_initial_lbl = Label.new()
		_opp_initial_lbl.text = str(_opponent.get("name", "S")).substr(0, 1).to_upper()
		_opp_initial_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_opp_initial_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_opp_initial_lbl.add_theme_font_size_override("font_size", 34)
		_opp_initial_lbl.add_theme_color_override("font_color", Color.WHITE)
		_apply_font(_opp_initial_lbl, _font_black)
		av_panel.add_child(_opp_initial_lbl)
	else:
		var ysb := StyleBoxFlat.new()
		ysb.bg_color = Color("f4e4bc")
		ysb.set_corner_radius_all(20)
		av_panel.add_theme_stylebox_override("panel", ysb)
		_you_avatar_tex = TextureRect.new()
		_you_avatar_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_you_avatar_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		av_panel.add_child(_you_avatar_tex)

	var info_col := VBoxContainer.new()
	info_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_col.add_theme_constant_override("separation", 2)
	hbox.add_child(info_col)

	var top_info := HBoxContainer.new()
	top_info.add_theme_constant_override("separation", 10)
	info_col.add_child(top_info)

	var name_lbl := Label.new()
	name_lbl.add_theme_font_size_override("font_size", 30)
	name_lbl.add_theme_color_override("font_color", Color.WHITE)
	_apply_font(name_lbl, _font_bold)
	top_info.add_child(name_lbl)

	var sub_row := HBoxContainer.new()
	sub_row.add_theme_constant_override("separation", 6)
	info_col.add_child(sub_row)

	var caps_box := HBoxContainer.new()
	caps_box.add_theme_constant_override("separation", 2)
	sub_row.add_child(caps_box)

	if is_opp:
		_opp_name_lbl = name_lbl
		_opp_caps_box = caps_box
		_opp_think_lbl = Label.new()
		_opp_think_lbl.text = "Thinking..."
		_opp_think_lbl.add_theme_font_size_override("font_size", 22)
		_opp_think_lbl.add_theme_color_override("font_color", Color("93c5fd"))
		_apply_font(_opp_think_lbl, _font_medium)
		_opp_think_lbl.visible = false
		sub_row.add_child(_opp_think_lbl)
	else:
		_you_name_lbl = name_lbl
		_you_caps_box = caps_box

	var clk_panel := PanelContainer.new()
	clk_panel.custom_minimum_size = Vector2(148, 66)
	var csb := StyleBoxFlat.new()
	csb.bg_color = Color("181e27")
	csb.set_corner_radius_all(18)
	csb.content_margin_left = 16
	csb.content_margin_right = 16
	clk_panel.add_theme_stylebox_override("panel", csb)
	hbox.add_child(clk_panel)

	var clk_lbl := Label.new()
	clk_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	clk_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	clk_lbl.add_theme_font_size_override("font_size", 32)
	clk_lbl.add_theme_color_override("font_color", Color.WHITE)
	_apply_font(clk_lbl, _font_black)
	clk_panel.add_child(clk_lbl)

	if is_opp:
		_opp_clock_panel = clk_panel
		_opp_clock_lbl = clk_lbl
	else:
		_you_clock_panel = clk_panel
		_you_clock_lbl = clk_lbl

	return strip


func _make_speech_bubble() -> PanelContainer:
	var p := PanelContainer.new()
	p.visible = false
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("faf1dc")
	sb.border_color = Color("b89861")
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(22)
	sb.content_margin_left = 18
	sb.content_margin_right = 18
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	p.add_theme_stylebox_override("panel", sb)
	var lbl := Label.new()
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", 24)
	lbl.add_theme_color_override("font_color", Color("1f2937"))
	_apply_font(lbl, _font_bold)
	p.add_child(lbl)
	if _opp_bubble == null:
		_opp_bubble_lbl = lbl
	else:
		_you_bubble_lbl = lbl
	return p


func _make_action_btn(txt: String, bg: Color, fg: Color, lip_col: Color = Color(0, 0, 0, 0)) -> Button:
	var resolved_lip: Color = bg.darkened(0.42) if lip_col.a <= 0.01 else lip_col
	return TabletopUITheme.create_3d_button(txt, bg, resolved_lip, fg, _font_bold, 28, 90.0, 24, 7)


func _build_react_picker() -> void:
	_react_picker = PanelContainer.new()
	_react_picker.visible = false
	_react_picker.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_react_picker.offset_left = 40
	_react_picker.offset_right = -40
	_react_picker.offset_top = -320
	_react_picker.offset_bottom = -170
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("faf1dc")
	sb.border_color = Color("b89861")
	sb.set_border_width_all(4)
	sb.set_corner_radius_all(28)
	sb.set_content_margin_all(14)
	_react_picker.add_theme_stylebox_override("panel", sb)
	add_child(_react_picker)

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	_react_picker.add_child(grid)

	for phrase in ["Good luck!", "Nice move!", "Oops!", "Well played!"]:
		var btn := Button.new()
		btn.text = phrase
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.focus_mode = Control.FOCUS_NONE
		btn.custom_minimum_size = Vector2(0, 56)
		btn.add_theme_font_size_override("font_size", 24)
		btn.add_theme_color_override("font_color", Color("232933"))
		_apply_font(btn, _font_bold)
		var bsb := StyleBoxFlat.new()
		bsb.bg_color = Color("efe2c4")
		bsb.set_corner_radius_all(16)
		btn.add_theme_stylebox_override("normal", bsb)
		btn.pressed.connect(func():
			_react_picker.visible = false
			_sfx.play_ui_tap()
			_show_bubble(false, phrase)
			if phrase == "Good luck!" and _rng.randf() < 0.75:
				get_tree().create_timer(0.8).timeout.connect(func():
					if _match_active:
						_show_bubble(true, "You too!")
				)
			elif phrase == "Nice move!" and _rng.randf() < 0.65:
				get_tree().create_timer(0.75).timeout.connect(func():
					if _match_active:
						_show_bubble(true, "Thanks!")
				)
		)
		grid.add_child(btn)


func _build_toast_pill() -> void:
	var c := CenterContainer.new()
	c.set_anchors_preset(Control.PRESET_TOP_WIDE)
	c.offset_top = 185
	c.offset_bottom = 250
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(c)

	_toast_pill = PanelContainer.new()
	_toast_pill.visible = false
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.08, 0.11, 0.16, 0.94)
	sb.set_corner_radius_all(22)
	sb.content_margin_left = 26
	sb.content_margin_right = 26
	sb.content_margin_top = 10
	sb.content_margin_bottom = 10
	_toast_pill.add_theme_stylebox_override("panel", sb)
	c.add_child(_toast_pill)

	_toast_lbl = Label.new()
	_toast_lbl.add_theme_font_size_override("font_size", 26)
	_toast_lbl.add_theme_color_override("font_color", Color("ffe074"))
	_apply_font(_toast_lbl, _font_bold)
	_toast_pill.add_child(_toast_lbl)


func _build_result_modal() -> void:
	_result_modal = Control.new()
	_result_modal.visible = false
	_result_modal.set_anchors_preset(Control.PRESET_FULL_RECT)
	_result_modal.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_result_modal)

	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.03, 0.05, 0.08, 0.68)
	_result_modal.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_result_modal.add_child(center)

	var lip := PanelContainer.new()
	lip.custom_minimum_size = Vector2(780, 0)
	var lsb := StyleBoxFlat.new()
	lsb.bg_color = Color("b89861")
	lsb.set_corner_radius_all(42)
	lsb.content_margin_bottom = 16
	lip.add_theme_stylebox_override("panel", lsb)
	center.add_child(lip)

	var face := PanelContainer.new()
	var fsb := StyleBoxFlat.new()
	fsb.bg_color = Color("faf1dc")
	fsb.set_corner_radius_all(40)
	fsb.content_margin_left = 40
	fsb.content_margin_right = 40
	fsb.content_margin_top = 38
	fsb.content_margin_bottom = 38
	face.add_theme_stylebox_override("panel", fsb)
	lip.add_child(face)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 18)
	face.add_child(vbox)

	_res_title_lbl = Label.new()
	_res_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_res_title_lbl.add_theme_font_size_override("font_size", 56)
	_apply_font(_res_title_lbl, _font_black)
	vbox.add_child(_res_title_lbl)

	_res_reason_lbl = Label.new()
	_res_reason_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_res_reason_lbl.add_theme_font_size_override("font_size", 28)
	_res_reason_lbl.add_theme_color_override("font_color", Color("4b5563"))
	_apply_font(_res_reason_lbl, _font_medium)
	vbox.add_child(_res_reason_lbl)

	_res_status_lbl = Label.new()
	_res_status_lbl.visible = false
	_res_status_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_res_status_lbl.add_theme_font_size_override("font_size", 24)
	_res_status_lbl.add_theme_color_override("font_color", Color("6e5226"))
	_apply_font(_res_status_lbl, _font_bold)
	vbox.add_child(_res_status_lbl)

	_rematch_btn = _make_action_btn("Rematch", Color("22b573"), Color.WHITE, Color("15803d"))
	_rematch_btn.custom_minimum_size = Vector2(0, 92)
	_rematch_btn.pressed.connect(_on_rematch_pressed)
	vbox.add_child(_rematch_btn)

	var new_btn := _make_action_btn("Find New Opponent", TabletopUITheme.OBSIDIAN_FACE, Color.WHITE, TabletopUITheme.OBSIDIAN_LIP)
	new_btn.custom_minimum_size = Vector2(0, 92)
	new_btn.pressed.connect(_on_new_opponent_pressed)
	vbox.add_child(new_btn)

	var lobby_btn := _make_action_btn("Back to Home", Color("e5d7b8"), TabletopUITheme.TEXT_DARK, TabletopUITheme.CREAM_LIP)
	lobby_btn.custom_minimum_size = Vector2(0, 84)
	lobby_btn.pressed.connect(func():
		_sfx.play_ui_tap()
		SceneTransition.change_scene("res://scenes/Hub.tscn", SceneTransition.Style.HEX_IRIS, Color("111822"), 0.24, 0.32)
	)
	vbox.add_child(lobby_btn)


func _start_match() -> void:
	if _opp_task_id != -1:
		WorkerThreadPool.wait_for_task_completion(_opp_task_id)
		_opp_task_id = -1

	_rules = ArenaChessRules.new()
	_match_session_id += 1
	_you_clock_sec = float(_time_minutes * 60)
	_opp_clock_sec = float(_time_minutes * 60)
	_match_active = true
	_resign_armed = false
	_draw_cooldown = 0.0
	_resign_btn.text = "Resign"
	_result_modal.visible = false
	if _mm_overlay != null:
		_mm_overlay.visible = false
	_react_picker.visible = false
	_rematch_btn.disabled = false
	_res_status_lbl.visible = false

	_opp_name_lbl.text = "%s (%s)" % [str(_opponent.get("name", "Player")), str(_opponent.get("region", "GL"))]
	_opp_initial_lbl.text = str(_opponent.get("name", "P")).substr(0, 1).to_upper()
	var opp_av_sb := StyleBoxFlat.new()
	opp_av_sb.bg_color = Color(str(_opponent.get("avatar_hex", "3b82f6")))
	opp_av_sb.set_corner_radius_all(20)
	_opp_avatar_panel.add_theme_stylebox_override("panel", opp_av_sb)
	_you_name_lbl.text = "You"

	var av_p := ChessConstants.piece_texture_path(ChessConstants.make_piece(_player_color, ChessConstants.TYPE_KING))
	if ResourceLoader.exists(av_p):
		_you_avatar_tex.texture = load(av_p)

	_board_view.setup_match(_rules.state.clone(), _player_color)
	_refresh_captures()
	_refresh_clock_labels()
	_update_turn_indicators()

	if _rng.randf() < 0.45:
		get_tree().create_timer(0.9).timeout.connect(func():
			if _match_active:
				_show_bubble(true, "Good luck!")
		)

	if _rules.state.turn == _opp_color:
		_kick_opponent_turn()


func _refresh_clock_labels() -> void:
	_you_clock_lbl.text = "%02d:%02d" % [int(_you_clock_sec) / 60, int(_you_clock_sec) % 60]
	_opp_clock_lbl.text = "%02d:%02d" % [int(_opp_clock_sec) / 60, int(_opp_clock_sec) % 60]

	_you_clock_lbl.add_theme_color_override("font_color", Color("f87171") if _you_clock_sec < 15.0 else Color.WHITE)
	_opp_clock_lbl.add_theme_color_override("font_color", Color("f87171") if _opp_clock_sec < 15.0 else Color.WHITE)


func _update_turn_indicators() -> void:
	var your_turn: bool = _match_active and _rules.state.turn == _player_color
	_board_view.input_enabled = your_turn
	_opp_think_lbl.visible = _match_active and (not your_turn)

	var y_sb: StyleBoxFlat = _you_clock_panel.get_theme_stylebox("panel").duplicate()
	y_sb.bg_color = Color("2e7569") if your_turn else Color("111620")
	_you_clock_panel.add_theme_stylebox_override("panel", y_sb)

	var o_sb: StyleBoxFlat = _opp_clock_panel.get_theme_stylebox("panel").duplicate()
	o_sb.bg_color = Color("2e7569") if (_match_active and not your_turn) else Color("111620")
	_opp_clock_panel.add_theme_stylebox_override("panel", o_sb)

	if _you_strip_face != null:
		var yf: StyleBoxFlat = _you_strip_face.get_theme_stylebox("panel").duplicate()
		yf.border_color = TabletopUITheme.GOLD_RIM if your_turn else Color(1, 1, 1, 0.12)
		_you_strip_face.add_theme_stylebox_override("panel", yf)
	if _opp_strip_face != null:
		var of: StyleBoxFlat = _opp_strip_face.get_theme_stylebox("panel").duplicate()
		of.border_color = TabletopUITheme.GOLD_RIM if (_match_active and not your_turn) else Color(1, 1, 1, 0.12)
		_opp_strip_face.add_theme_stylebox_override("panel", of)


func _refresh_captures() -> void:
	_fill_caps(_you_caps_box, _rules.captured_by_white if _player_color == ChessConstants.WHITE else _rules.captured_by_black, _opp_color)
	_fill_caps(_opp_caps_box, _rules.captured_by_black if _player_color == ChessConstants.WHITE else _rules.captured_by_white, _player_color)


func _fill_caps(box: HBoxContainer, types: Array[int], captured_color: int) -> void:
	for ch in box.get_children():
		ch.queue_free()
	var shown := types.slice(maxi(0, types.size() - 6), types.size())
	for pt in shown:
		var tr := TextureRect.new()
		tr.custom_minimum_size = Vector2(26, 26)
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		var ppath := ChessConstants.piece_texture_path(ChessConstants.make_piece(captured_color, int(pt)))
		if ResourceLoader.exists(ppath):
			tr.texture = load(ppath)
		box.add_child(tr)


func _on_player_move_attempted(from_sq: int, to_sq: int) -> void:
	if not _match_active or _rules.state.turn != _player_color:
		return
	var matching: Array[int] = []
	for m in _board_view.get_legal_moves():
		if ChessConstants.move_from(m) == from_sq and ChessConstants.move_to(m) == to_sq:
			matching.append(m)
	if matching.is_empty():
		return
	if matching.size() > 1:
		_pending_promo_from = from_sq
		_pending_promo_to = to_sq
		_promo_popup.open_popup_for_color(_player_color)
		return
	_execute_move(matching[0], true)


func _on_promotion_chosen(promo_type: int) -> void:
	if _pending_promo_from < 0 or _pending_promo_to < 0:
		return
	var m := ChessConstants.pack_move(_pending_promo_from, _pending_promo_to, promo_type)
	_pending_promo_from = -1
	_pending_promo_to = -1
	_execute_move(m, true)


func _execute_move(m: int, by_player: bool) -> void:
	_resign_armed = false
	_resign_btn.text = "Resign"

	var eval := _rules.apply_move(m)
	_board_view.play_visual_move(m, _rules.state.clone())
	_refresh_captures()

	var status: String = str(eval["status"])
	var captured: int = int(eval.get("captured", ChessConstants.EMPTY))
	var in_chk: bool = bool(eval.get("in_check", false))

	if status == "checkmate":
		var ksq := _rules.state.white_king_sq if _rules.state.turn == ChessConstants.WHITE else _rules.state.black_king_sq
		_board_view.play_checkmate_vfx(ksq)
		var res_str := "win" if int(eval["winner"]) == _player_color else "loss"
		_finish_match(res_str, "Checkmate")
		return
	elif status != "playing":
		_finish_match("draw", str(eval["reason"]))
		return

	if in_chk:
		var chk_ksq := _rules.state.white_king_sq if _rules.state.turn == ChessConstants.WHITE else _rules.state.black_king_sq
		_board_view.trigger_check_vfx(chk_ksq)
		_sfx.play_check()
		if by_player:
			Haptics.check()
	elif captured != ChessConstants.EMPTY:
		_sfx.play_capture()
		if by_player:
			Haptics.capture()
	else:
		_sfx.play_move()
		if by_player:
			Haptics.move()

	_update_turn_indicators()
	if _rules.state.turn == _opp_color:
		if ArenaMatchEngine.should_resign(_rules.state, _opp_color, _rules.move_count):
			get_tree().create_timer(0.95).timeout.connect(func():
				if _match_active:
					_finish_match("win", "Opponent Resigned")
			)
		else:
			_kick_opponent_turn()


func _kick_opponent_turn() -> void:
	_opp_wait_timer = 0.0
	_opp_target_think = 1.2
	_opp_mutex.lock()
	_opp_result_ready = false
	_opp_chosen_result = {}
	_opp_mutex.unlock()

	var state_copy := _rules.state.clone()
	var rating: int = int(_opponent.get("rating", 1000))
	var clk: float = _opp_clock_sec
	_opp_task_id = WorkerThreadPool.add_task(func():
		var res := ArenaMatchEngine.pick_move(state_copy, rating, clk)
		_opp_mutex.lock()
		_opp_chosen_result = res
		_opp_result_ready = true
		_opp_mutex.unlock()
		call_deferred("_sync_opp_think_target", float(res.get("think_sec", 1.1)))
	, true, "ArenaOpponentSearch")


func _sync_opp_think_target(sec: float) -> void:
	_opp_target_think = sec


func _apply_opponent_move(res: Dictionary) -> void:
	if _opp_task_id != -1:
		WorkerThreadPool.wait_for_task_completion(_opp_task_id)
		_opp_task_id = -1
	_opp_mutex.lock()
	_opp_result_ready = false
	_opp_mutex.unlock()

	if not _match_active or _rules.state.turn != _opp_color:
		return
	var m: int = int(res.get("move", 0))
	if m == 0:
		return
	_execute_move(m, false)


func _on_draw_offered() -> void:
	if not _match_active:
		return
	if _draw_cooldown > 0.0:
		_show_toast("Wait before offering again")
		return
	_sfx.play_ui_tap()
	_draw_cooldown = 18.0
	_show_toast("Draw offer sent...")
	var st_copy := _rules.state.clone()
	var mcnt := _rules.move_count
	get_tree().create_timer(0.95).timeout.connect(func():
		if not _match_active:
			return
		if ArenaMatchEngine.should_accept_draw(st_copy, _opp_color, mcnt):
			_finish_match("draw", "By Agreement")
		else:
			_show_toast("Opponent declined draw")
	)


func _on_resign_pressed() -> void:
	if not _match_active:
		return
	_sfx.play_ui_tap()
	if not _resign_armed:
		_resign_armed = true
		_resign_btn.text = "Confirm?"
		get_tree().create_timer(3.0).timeout.connect(func():
			if _match_active and _resign_armed:
				_resign_armed = false
				_resign_btn.text = "Resign"
		)
		return
	_finish_match("loss", "You Resigned")


func _finish_match(outcome: String, reason: String) -> void:
	if not _match_active:
		return
	_match_active = false
	_board_view.input_enabled = false
	_opp_think_lbl.visible = false
	_react_picker.visible = false

	var opp_rating := int(_opponent.get("rating", 1000))
	SaveManager.record_arena_result(outcome, opp_rating)

	if outcome == "win":
		_sfx.play_win()
		Haptics.victory()
		_res_title_lbl.text = "Victory!"
		_res_title_lbl.add_theme_color_override("font_color", Color("16a34a"))
		if _rng.randf() < 0.7:
			_show_bubble(true, "GG!")
	elif outcome == "loss":
		_sfx.play_fail()
		Haptics.fail()
		_res_title_lbl.text = "Defeat"
		_res_title_lbl.add_theme_color_override("font_color", Color("b91c1c"))
	else:
		_sfx.play_hint(1)
		Haptics.tap()
		_res_title_lbl.text = "Draw"
		_res_title_lbl.add_theme_color_override("font_color", Color("4b5563"))

	_res_reason_lbl.text = "%s • vs %s" % [reason, str(_opponent.get("name", "Player"))]
	_result_modal.visible = true
	_result_modal.modulate.a = 0.0
	var rtw := create_tween()
	rtw.tween_property(_result_modal, "modulate:a", 1.0, 0.18)


func _on_rematch_pressed() -> void:
	_sfx.play_ui_tap()
	_rematch_btn.disabled = true
	_res_status_lbl.text = "Waiting for opponent..."
	_res_status_lbl.visible = true
	var sess: int = _match_session_id
	get_tree().create_timer(1.05).timeout.connect(func():
		if sess != _match_session_id or _match_active:
			return
		if _rng.randf() < 0.68:
			_player_color = 1 - _player_color
			_opp_color = 1 - _player_color
			_start_match()
		else:
			_res_status_lbl.text = "Opponent left — finding new match..."
			get_tree().create_timer(0.85).timeout.connect(func():
				if sess == _match_session_id and not _match_active:
					_on_new_opponent_pressed()
			)
	)


func _on_new_opponent_pressed() -> void:
	_sfx.play_ui_tap()
	_match_session_id += 1
	_result_modal.visible = false
	if _mm_overlay != null:
		_mm_overlay.start_search()


func _on_new_match_ready(cfg: Dictionary) -> void:
	if _mm_overlay != null:
		_mm_overlay.visible = false
	_player_color = int(cfg.get("player_color", ChessConstants.WHITE))
	_opp_color = 1 - _player_color
	_time_minutes = int(cfg.get("time_minutes", 10))
	var raw_opp: Variant = cfg.get("opponent", {})
	if raw_opp is Dictionary and not raw_opp.is_empty():
		_opponent = raw_opp.duplicate()
	_start_match()


func _toggle_react_picker() -> void:
	_sfx.play_ui_tap()
	_react_picker.visible = not _react_picker.visible


func _show_bubble(is_opp: bool, msg: String) -> void:
	var panel := _opp_bubble if is_opp else _you_bubble
	var lbl := _opp_bubble_lbl if is_opp else _you_bubble_lbl
	lbl.text = msg
	panel.visible = true
	panel.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(panel, "modulate:a", 1.0, 0.14)
	tw.tween_interval(1.8)
	tw.tween_property(panel, "modulate:a", 0.0, 0.25)
	tw.tween_callback(func(): panel.visible = false)


func _show_toast(msg: String) -> void:
	if _toast_tw and _toast_tw.is_valid():
		_toast_tw.kill()
	_toast_lbl.text = msg
	_toast_pill.visible = true
	_toast_pill.modulate.a = 0.0
	_toast_tw = create_tween()
	_toast_tw.tween_property(_toast_pill, "modulate:a", 1.0, 0.14)
	_toast_tw.tween_interval(1.4)
	_toast_tw.tween_property(_toast_pill, "modulate:a", 0.0, 0.24)
	_toast_tw.tween_callback(func(): _toast_pill.visible = false)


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
	_root_margin.add_theme_constant_override("margin_top", int(clampf(top_px + 18.0, 62.0, 180.0)))
	_root_margin.add_theme_constant_override("margin_bottom", int(clampf(bottom_px + 24.0, 40.0, 160.0)))
	if _promo_popup != null:
		_promo_popup.set_bottom_margin(clampf(bottom_px + 44.0, 96.0, 200.0))


func _toggle_sound() -> void:
	SaveManager.sound_enabled = not SaveManager.sound_enabled
	SaveManager.save_progress()
	_sfx.set_sound_enabled(SaveManager.sound_enabled)
	if SaveManager.sound_enabled:
		_sfx.play_ui_tap()
	_sound_btn.icon_kind = CircleIconButton.IconKind.SOUND_ON if SaveManager.sound_enabled else CircleIconButton.IconKind.SOUND_OFF
	_sound_btn.queue_redraw()


func _on_back_pressed() -> void:
	_sfx.play_ui_tap()
	if _match_active:
		_on_resign_pressed()
		return
	SceneTransition.change_scene("res://scenes/Hub.tscn", SceneTransition.Style.HEX_IRIS, Color("111822"), 0.24, 0.32)
