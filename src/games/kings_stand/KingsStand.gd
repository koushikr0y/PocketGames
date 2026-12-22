extends Control

## King's Stand (Turn-Based Tactical Survival) scene controller:
## Crimson Terracotta felt backdrop, 2-row mobile HUD, Wave & Score pills,
## interactive Royal Boon bar (Shield, Knight Leap toggle, Sweep), wave-clear
## 1-of-3 Royal Boon modal, single-run tactical Undo, and persistent active run save.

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

var _wave_lbl: Label
var _score_lbl: Label
var _best_lbl: Label
var _shield_lbl: Label
var _sweep_lbl: Label
var _leap_btn: Button
var _status_banner: Label

var _board_view: KingsStandBoardView
var _undo_btn: CircleIconButton
var _sound_btn: CircleIconButton
var _help_popup: HowToPlayPopup
var _boon_modal: Control
var _boon_cards_box: VBoxContainer
var _gameover_modal: Control
var _go_title_lbl: Label
var _go_sub_lbl: Label
var _go_undo_btn: Button
var _sfx: SoundFX

var _board: KingsStandBoard
var _turn_busy: bool = false


func _ready() -> void:
	_init_fonts()
	_build_ui()
	resized.connect(_apply_safe_area_margins)
	call_deferred("_apply_safe_area_margins")
	_start_or_resume_run()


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

	# Crimson Terracotta matte felt backdrop
	_bg = ColorRect.new()
	_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bg_mat = Board3DAssets.create_matte_felt_material(ChessConstants.THEME_COLORS[2])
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
	root_vbox.add_theme_constant_override("separation", 10)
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
	restart_btn.pressed.connect(_on_new_run_pressed)
	right_tools.add_child(restart_btn)

	_sound_btn = CircleIconButton.new()
	_sound_btn.custom_minimum_size = Vector2(104, 104)
	_sound_btn.icon_kind = CircleIconButton.IconKind.SOUND_ON if SaveManager.sound_enabled else CircleIconButton.IconKind.SOUND_OFF
	_sound_btn.circle_mode = false
	_sound_btn.pressed.connect(_toggle_sound)
	right_tools.add_child(_sound_btn)

	var title_box := VBoxContainer.new()
	title_box.alignment = BoxContainer.ALIGNMENT_CENTER
	title_box.add_theme_constant_override("separation", 6)
	top_bar.add_child(title_box)

	_wave_lbl = Label.new()
	_wave_lbl.text = "Wave 1"
	_wave_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_wave_lbl.add_theme_font_size_override("font_size", 36)
	_wave_lbl.add_theme_color_override("font_color", Color(1, 1, 1, 0.90))
	_apply_font(_wave_lbl, _font_bold)
	title_box.add_child(_wave_lbl)

	var game_title := Label.new()
	game_title.text = "King's Stand"
	game_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	game_title.add_theme_font_size_override("font_size", 70)
	game_title.add_theme_color_override("font_color", Color.WHITE)
	game_title.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.30))
	game_title.add_theme_constant_override("shadow_offset_x", 0)
	game_title.add_theme_constant_override("shadow_offset_y", 4)
	_apply_font(game_title, _font_black)
	title_box.add_child(game_title)

	var score_row := HBoxContainer.new()
	score_row.alignment = BoxContainer.ALIGNMENT_CENTER
	score_row.add_theme_constant_override("separation", 14)
	title_box.add_child(score_row)

	var sc_res := TabletopUITheme.make_tactile_pill("", "SCORE 0", _font_bold, _font_black, false, Color.WHITE)
	score_row.add_child(sc_res.panel)
	_score_lbl = sc_res.val_lbl

	var best_res := TabletopUITheme.make_tactile_pill("", "BEST 0", _font_bold, _font_black, false, TabletopUITheme.GOLD_ACCENT)
	score_row.add_child(best_res.panel)
	_best_lbl = best_res.val_lbl

	# --- ROYAL BOONS STATUS BAR ---
	var boon_bar := HBoxContainer.new()
	boon_bar.alignment = BoxContainer.ALIGNMENT_CENTER
	boon_bar.add_theme_constant_override("separation", 14)
	root_vbox.add_child(boon_bar)

	var shield_res := TabletopUITheme.make_tactile_pill("", "SHIELD 1", _font_bold, _font_bold, false, Color("93c5fd"))
	boon_bar.add_child(shield_res.panel)
	_shield_lbl = shield_res.val_lbl

	_leap_btn = Button.new()
	_leap_btn.text = "LEAP ×1"
	_leap_btn.focus_mode = Control.FOCUS_NONE
	_leap_btn.custom_minimum_size = Vector2(210, 58)
	_leap_btn.add_theme_font_size_override("font_size", 26)
	_apply_font(_leap_btn, _font_black)
	_leap_btn.pressed.connect(_on_leap_toggle_pressed)
	boon_bar.add_child(_leap_btn)

	var sweep_res := TabletopUITheme.make_tactile_pill("", "SWEEP Lv0", _font_bold, _font_bold, false, Color("fde68a"))
	boon_bar.add_child(sweep_res.panel)
	_sweep_lbl = sweep_res.val_lbl

	# --- 3D BOARD ---
	var board_holder := Control.new()
	board_holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_vbox.add_child(board_holder)

	_board_view = KingsStandBoardView.new()
	_board_view.set_anchors_preset(Control.PRESET_FULL_RECT)
	_board_view.move_requested.connect(_on_king_move_requested)
	board_holder.add_child(_board_view)

	# --- BOTTOM SINGLE-USE UNDO BAR ---
	var bottom_bar := HBoxContainer.new()
	bottom_bar.alignment = BoxContainer.ALIGNMENT_CENTER
	bottom_bar.custom_minimum_size = Vector2(0, 204)
	root_vbox.add_child(bottom_bar)

	_undo_btn = CircleIconButton.new()
	_undo_btn.icon_kind = CircleIconButton.IconKind.UNDO
	_undo_btn.pressed.connect(_on_undo_pressed)
	bottom_bar.add_child(_undo_btn)

	# --- FLOATING STATUS ALERT ("CHECK!", "SHIELD SAVED!", "WAVE CLEARED!") ---
	_status_banner = Label.new()
	_status_banner.text = "CHECK!"
	_status_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_banner.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_status_banner.offset_left = -380
	_status_banner.offset_right = 380
	_status_banner.offset_top = 415
	_status_banner.offset_bottom = 515
	_status_banner.add_theme_font_size_override("font_size", 64)
	_status_banner.add_theme_color_override("font_color", Color("ffe074"))
	_status_banner.add_theme_color_override("font_outline_color", Color(0.08, 0.04, 0.04, 0.94))
	_status_banner.add_theme_constant_override("outline_size", 10)
	_status_banner.visible = false
	_status_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_apply_font(_status_banner, _font_black)
	add_child(_status_banner)

	_build_boon_modal()
	_build_gameover_modal()

	_help_popup = HowToPlayPopup.new()
	_help_popup.set_rules(
		"King's Stand",
		[
			["1", "Stay Out of Check", "Move your King onto green squares or capture attackers. Red tiles are threatened."],
			["2", "Royal Boons", "Clear each wave to draft Shield charges, Knight Leap jumps, or Sweep knockback."],
			["3", "One Tactical Undo", "Tap LEAP before moving for a Knight jump. You get 1 Undo per survival run."],
		],
		"TACTICAL SURVIVAL"
	)
	add_child(_help_popup)


func _build_boon_modal() -> void:
	_boon_modal = Control.new()
	_boon_modal.visible = false
	_boon_modal.set_anchors_preset(Control.PRESET_FULL_RECT)
	_boon_modal.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_boon_modal)

	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.04, 0.03, 0.05, 0.65)
	_boon_modal.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_boon_modal.add_child(center)

	var outer_card := PanelContainer.new()
	outer_card.custom_minimum_size = Vector2(780, 0)
	var lip_sb := StyleBoxFlat.new()
	lip_sb.bg_color = Color("b89861")
	lip_sb.set_corner_radius_all(42)
	lip_sb.content_margin_bottom = 16
	lip_sb.shadow_color = Color(0, 0, 0, 0.45)
	lip_sb.shadow_size = 28
	lip_sb.shadow_offset = Vector2(0, 14)
	outer_card.add_theme_stylebox_override("panel", lip_sb)
	center.add_child(outer_card)

	var face := PanelContainer.new()
	var fsb := StyleBoxFlat.new()
	fsb.bg_color = Color("faf1dc")
	fsb.set_corner_radius_all(40)
	fsb.content_margin_left = 36
	fsb.content_margin_right = 36
	fsb.content_margin_top = 34
	fsb.content_margin_bottom = 34
	face.add_theme_stylebox_override("panel", fsb)
	outer_card.add_child(face)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 20)
	face.add_child(vbox)

	var hdr := Label.new()
	hdr.text = "Wave Cleared!"
	hdr.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hdr.add_theme_font_size_override("font_size", 48)
	hdr.add_theme_color_override("font_color", Color("232933"))
	_apply_font(hdr, _font_black)
	vbox.add_child(hdr)

	var sub := Label.new()
	sub.text = "Choose a Royal Boon before the next wave"
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_font_size_override("font_size", 26)
	sub.add_theme_color_override("font_color", Color("6b6f75"))
	_apply_font(sub, _font_medium)
	vbox.add_child(sub)

	_boon_cards_box = VBoxContainer.new()
	_boon_cards_box.add_theme_constant_override("separation", 14)
	vbox.add_child(_boon_cards_box)


func _build_gameover_modal() -> void:
	_gameover_modal = Control.new()
	_gameover_modal.visible = false
	_gameover_modal.set_anchors_preset(Control.PRESET_FULL_RECT)
	_gameover_modal.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_gameover_modal)

	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.03, 0.03, 0.05, 0.62)
	_gameover_modal.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_gameover_modal.add_child(center)

	var outer_card := PanelContainer.new()
	outer_card.custom_minimum_size = Vector2(760, 0)
	var lip_sb := StyleBoxFlat.new()
	lip_sb.bg_color = Color("b89861")
	lip_sb.set_corner_radius_all(42)
	lip_sb.content_margin_bottom = 16
	lip_sb.shadow_color = Color(0, 0, 0, 0.45)
	lip_sb.shadow_size = 28
	lip_sb.shadow_offset = Vector2(0, 14)
	outer_card.add_theme_stylebox_override("panel", lip_sb)
	center.add_child(outer_card)

	var face := PanelContainer.new()
	var fsb := StyleBoxFlat.new()
	fsb.bg_color = Color("faf1dc")
	fsb.set_corner_radius_all(40)
	fsb.content_margin_left = 40
	fsb.content_margin_right = 40
	fsb.content_margin_top = 38
	fsb.content_margin_bottom = 38
	face.add_theme_stylebox_override("panel", fsb)
	outer_card.add_child(face)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 20)
	face.add_child(vbox)

	_go_title_lbl = Label.new()
	_go_title_lbl.text = "Checkmate!"
	_go_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_go_title_lbl.add_theme_font_size_override("font_size", 54)
	_go_title_lbl.add_theme_color_override("font_color", Color("873e3c"))
	_apply_font(_go_title_lbl, _font_black)
	vbox.add_child(_go_title_lbl)

	_go_sub_lbl = Label.new()
	_go_sub_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_go_sub_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_go_sub_lbl.add_theme_font_size_override("font_size", 30)
	_go_sub_lbl.add_theme_color_override("font_color", Color("3d434d"))
	_apply_font(_go_sub_lbl, _font_medium)
	vbox.add_child(_go_sub_lbl)

	_go_undo_btn = _make_cream_cta("Use Tactical Undo (1)", Color("3b82f6"), Color("2563eb"))
	_go_undo_btn.pressed.connect(_on_undo_pressed)
	vbox.add_child(_go_undo_btn)

	var retry_btn := _make_cream_cta("New Run", Color("242b35"), Color("2e3744"))
	retry_btn.pressed.connect(_on_new_run_pressed)
	vbox.add_child(retry_btn)


func _make_cream_cta(txt: String, bg_col: Color, hov_col: Color) -> Button:
	var btn := TabletopUITheme.create_3d_button(txt, bg_col, bg_col.darkened(0.42), Color.WHITE, _font_bold, 32, 96.0, 26, 7)
	var hov_sb: StyleBoxFlat = btn.get_theme_stylebox("hover").duplicate()
	hov_sb.bg_color = hov_col
	btn.add_theme_stylebox_override("hover", hov_sb)
	return btn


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


func _start_or_resume_run() -> void:
	var saved: Dictionary = SaveManager.kings_stand_active_run
	if not saved.is_empty():
		var restored := KingsStandBoard.deserialize(saved)
		if not restored.game_over:
			_board = restored
			_board_view.set_board(_board)
			_board_view.input_enabled = true
			_refresh_hud()
			if not _board.pending_boons.is_empty():
				_show_boon_modal()
			return
	_start_fresh_run()


func _start_fresh_run() -> void:
	_turn_busy = false
	_boon_modal.visible = false
	_gameover_modal.visible = false
	_status_banner.visible = false
	_set_dead_visual(false)
	_board = KingsStandBoard.new()
	_board_view.set_board(_board)
	_board_view.input_enabled = true
	SaveManager.update_kings_stand_run(_board.score, _board.wave, _board.serialize())
	_refresh_hud()


func _refresh_hud() -> void:
	if _board == null:
		return
	_wave_lbl.text = "Wave %d" % _board.wave
	var new_sc: String = "SCORE %d" % _board.score
	if _score_lbl.text != new_sc:
		_score_lbl.text = new_sc
		TabletopUITheme.pop_control(_score_lbl.get_parent().get_parent().get_parent() as Control, 1.10)
	var best_s: int = maxi(_board.score, SaveManager.kings_stand_best_score)
	_best_lbl.text = "BEST %d" % best_s

	var new_sh: String = "SHIELD %d" % _board.shield_charges
	if _shield_lbl.text != new_sh:
		_shield_lbl.text = new_sh
		TabletopUITheme.pop_control(_shield_lbl.get_parent().get_parent().get_parent() as Control, 1.10)
	var new_sw: String = "SWEEP Lv%d" % _board.sweep_level
	if _sweep_lbl.text != new_sw:
		_sweep_lbl.text = new_sw
		TabletopUITheme.pop_control(_sweep_lbl.get_parent().get_parent().get_parent() as Control, 1.10)

	_leap_btn.text = ("LEAP ARMED" if _board.leap_armed else "LEAP ×%d" % _board.leap_charges)
	_leap_btn.disabled = (_board.leap_charges <= 0 or _board.game_over)
	var lsb := StyleBoxFlat.new()
	lsb.bg_color = Color("f59e0b") if _board.leap_armed else TabletopUITheme.OBSIDIAN_FACE
	lsb.border_color = TabletopUITheme.GOLD_ACCENT if _board.leap_charges > 0 else Color(1, 1, 1, 0.16)
	lsb.set_border_width_all(2)
	lsb.set_corner_radius_all(20)
	lsb.shadow_color = TabletopUITheme.GOLD_LIP if _board.leap_armed else TabletopUITheme.OBSIDIAN_LIP
	lsb.shadow_size = 0
	lsb.shadow_offset = Vector2(0, 5)
	_leap_btn.add_theme_stylebox_override("normal", lsb)
	_leap_btn.add_theme_stylebox_override("hover", lsb)
	_leap_btn.add_theme_stylebox_override("pressed", lsb)
	_leap_btn.add_theme_color_override("font_color", TabletopUITheme.TEXT_DARK if _board.leap_armed else TabletopUITheme.GOLD_ACCENT)

	_undo_btn.disabled = (not _board.can_undo()) or _turn_busy
	_undo_btn.queue_redraw()


func _on_leap_toggle_pressed() -> void:
	if _board == null or _turn_busy:
		return
	if _board.toggle_leap():
		_sfx.play_select()
		Haptics.tap()
		TabletopUITheme.pop_control(_leap_btn, 1.09)
		_refresh_hud()
		_board_view.refresh_overlays()


func _on_king_move_requested(dest_sq: int) -> void:
	if _board == null or _turn_busy or _board.game_over:
		return
	var res := _board.move_king(dest_sq)
	if res.is_empty():
		return

	_turn_busy = true
	_board_view.input_enabled = false
	var captured: Dictionary = res.get("captured", {})
	if not captured.is_empty():
		_sfx.play_capture()
		_board_view.trigger_shake(0.045, 0.12)
		Haptics.capture()
	else:
		_sfx.play_move()
		Haptics.move()

	_board_view.play_turn_animation(res, func():
		_turn_busy = false
		if bool(res.get("shield_saved", false)):
			_sfx.play_hint(2)
			Haptics.check()
			_flash_banner("SHIELD SAVED!", Color("93c5fd"))
		elif bool(res.get("in_check", false)) and not bool(res.get("game_over", false)):
			_sfx.play_check()
			Haptics.check()
			_flash_banner("CHECK!", Color("fca5a5"))

		if bool(res.get("wave_cleared", false)):
			_sfx.play_win()
			Haptics.victory()
			SaveManager.update_kings_stand_run(_board.score, _board.wave, _board.serialize())
			_refresh_hud()
			_show_boon_modal()
		elif bool(res.get("game_over", false)):
			_sfx.play_fail()
			Haptics.fail()
			_set_dead_visual(true)
			SaveManager.update_kings_stand_run(_board.score, _board.wave, {})
			SaveManager.clear_kings_stand_run()
			_refresh_hud()
			_show_gameover_modal()
		else:
			SaveManager.update_kings_stand_run(_board.score, _board.wave, _board.serialize())
			_board_view.input_enabled = true
			_refresh_hud()
	)


func _show_boon_modal() -> void:
	for ch in _boon_cards_box.get_children():
		ch.queue_free()

	var catalog := {
		KingsStandBoard.BOON_KNIGHT_BOOTS: ["Knight Boots", "Gain +2 Knight Leap charges for L-jumps.", Color("fef3c7")],
		KingsStandBoard.BOON_ROYAL_SHIELD: ["Royal Shield", "Gain +1 Shield to survive a fatal Check.", Color("dbeafe")],
		KingsStandBoard.BOON_ROYAL_SWEEP: ["Royal Sweep", "Captures knock adjacent enemies back 1 tile.", Color("fce7f3")],
	}
	for boon_id in _board.pending_boons:
		var info: Array = catalog.get(boon_id, ["Royal Boon", "Strengthen your King.", Color.WHITE])
		var btn := Button.new()
		btn.focus_mode = Control.FOCUS_NONE
		btn.custom_minimum_size = Vector2(0, 118)
		var bsb := StyleBoxFlat.new()
		bsb.bg_color = info[2]
		bsb.border_color = TabletopUITheme.CREAM_LIP
		bsb.set_border_width_all(3)
		bsb.set_corner_radius_all(24)
		bsb.shadow_color = TabletopUITheme.CREAM_LIP
		bsb.shadow_size = 0
		bsb.shadow_offset = Vector2(0, 6)
		bsb.content_margin_left = 26
		bsb.content_margin_right = 26
		btn.add_theme_stylebox_override("normal", bsb)
		var bsb_h := bsb.duplicate()
		bsb_h.bg_color = info[2].lightened(0.08)
		btn.add_theme_stylebox_override("hover", bsb_h)
		btn.add_theme_stylebox_override("pressed", bsb_h)

		var row := VBoxContainer.new()
		row.set_anchors_preset(Control.PRESET_FULL_RECT)
		row.offset_left = 24
		row.offset_right = -24
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		btn.add_child(row)

		var t_lbl := Label.new()
		t_lbl.text = str(info[0])
		t_lbl.add_theme_font_size_override("font_size", 32)
		t_lbl.add_theme_color_override("font_color", Color("1f2937"))
		_apply_font(t_lbl, _font_black)
		row.add_child(t_lbl)

		var d_lbl := Label.new()
		d_lbl.text = str(info[1])
		d_lbl.add_theme_font_size_override("font_size", 23)
		d_lbl.add_theme_color_override("font_color", Color("4b5563"))
		_apply_font(d_lbl, _font_medium)
		row.add_child(d_lbl)

		btn.pressed.connect(func():
			_sfx.play_ui_tap()
			Haptics.capture()
			_boon_modal.visible = false
			_board.apply_boon(str(boon_id))
			_board_view.sync_from_board()
			_board_view.input_enabled = true
			SaveManager.update_kings_stand_run(_board.score, _board.wave, _board.serialize())
			_refresh_hud()
			_flash_banner("WAVE %d" % _board.wave, Color("ffe074"))
		)
		_boon_cards_box.add_child(btn)

	_boon_modal.visible = true
	_boon_modal.modulate.a = 0.0
	var b_mtw := create_tween()
	b_mtw.tween_property(_boon_modal, "modulate:a", 1.0, 0.16)
	var b_kids := _boon_cards_box.get_children()
	for idx in range(b_kids.size()):
		var bcard := b_kids[idx] as Control
		if bcard != null:
			bcard.pivot_offset = bcard.size * 0.5
			bcard.scale = Vector2(0.88, 0.88)
			bcard.modulate.a = 0.0
			var d := 0.06 + float(idx) * 0.055
			var ctw := create_tween().set_parallel(true)
			ctw.tween_property(bcard, "scale", Vector2.ONE, 0.22).set_delay(d).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			ctw.tween_property(bcard, "modulate:a", 1.0, 0.15).set_delay(d)


func _show_gameover_modal() -> void:
	_go_sub_lbl.text = "Survived to Wave %d\nScore: %d  •  Best: %d" % [
		_board.wave,
		_board.score,
		maxi(_board.score, SaveManager.kings_stand_best_score),
	]
	_go_undo_btn.visible = _board.can_undo()
	_gameover_modal.visible = true
	_gameover_modal.modulate.a = 0.0
	var gtw := create_tween()
	gtw.tween_property(_gameover_modal, "modulate:a", 1.0, 0.18)


func _flash_banner(txt: String, col: Color) -> void:
	_status_banner.text = txt
	_status_banner.add_theme_color_override("font_color", col)
	_status_banner.visible = true
	_status_banner.modulate.a = 0.0
	_status_banner.scale = Vector2(0.8, 0.8)
	_status_banner.pivot_offset = _status_banner.size * 0.5
	var tw := create_tween()
	tw.tween_property(_status_banner, "modulate:a", 1.0, 0.12)
	tw.parallel().tween_property(_status_banner, "scale", Vector2.ONE, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_interval(0.75)
	tw.tween_property(_status_banner, "modulate:a", 0.0, 0.24)
	tw.tween_callback(func(): _status_banner.visible = false)


func _set_dead_visual(enabled: bool) -> void:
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


func _on_undo_pressed() -> void:
	if _board == null or _turn_busy:
		return
	if _board.undo_last_move():
		_gameover_modal.visible = false
		_set_dead_visual(false)
		_sfx.play_undo()
		_board_view.sync_from_board()
		_board_view.input_enabled = true
		SaveManager.update_kings_stand_run(_board.score, _board.wave, _board.serialize())
		_refresh_hud()


func _on_new_run_pressed() -> void:
	_sfx.play_ui_tap()
	SaveManager.clear_kings_stand_run()
	_start_fresh_run()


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
	Haptics.tap()
	SceneTransition.change_scene("res://scenes/Hub.tscn", SceneTransition.Style.HEX_IRIS, Color("111822"), 0.24, 0.32)
