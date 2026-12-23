class_name CloudSavePopup
extends Control

## Cream-and-maple Google Play Games Cloud Save modal for Pocket King Hub.
## Lets players check auto sign-in status, sign in manually if needed, save now, or restore from cloud.

signal closed

const FONT_BLACK_PATH := "res://assets/fonts/Outfit-Black.ttf"
const FONT_BOLD_PATH := "res://assets/fonts/Outfit-Bold.ttf"
const FONT_MED_PATH := "res://assets/fonts/Outfit-Medium.ttf"

var _font_black: Font
var _font_bold: Font
var _font_medium: Font

var _backdrop: ColorRect
var _card: PanelContainer
var _status_pill: PanelContainer
var _status_pill_lbl: Label
var _status_note_lbl: Label
var _summary_lbl: Label
var _sign_in_btn: Button
var _save_now_btn: Button
var _restore_btn: Button
var _anim_tween: Tween


func _ready() -> void:
	visible = false
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	mouse_filter = Control.MOUSE_FILTER_STOP

	if ResourceLoader.exists(FONT_BLACK_PATH):
		_font_black = load(FONT_BLACK_PATH)
	if ResourceLoader.exists(FONT_BOLD_PATH):
		_font_bold = load(FONT_BOLD_PATH)
	if ResourceLoader.exists(FONT_MED_PATH):
		_font_medium = load(FONT_MED_PATH)

	_build_ui()
	SaveManager.cloud_status_changed.connect(_on_cloud_status_changed)
	SaveManager.progression_changed.connect(_refresh_view)


func _build_ui() -> void:
	_backdrop = ColorRect.new()
	_backdrop.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_backdrop.color = Color(0.03, 0.05, 0.08, 0.62)
	_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	_backdrop.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			hide_modal()
	)
	add_child(_backdrop)

	_card = PanelContainer.new()
	_card.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_card.custom_minimum_size = Vector2(760, 0)
	_card.mouse_filter = Control.MOUSE_FILTER_STOP

	var lip_sb := StyleBoxFlat.new()
	lip_sb.bg_color = Color("b89861")
	lip_sb.set_corner_radius_all(42)
	lip_sb.content_margin_bottom = 16
	lip_sb.shadow_color = Color(0.0, 0.0, 0.0, 0.42)
	lip_sb.shadow_size = 26
	lip_sb.shadow_offset = Vector2(0, 14)
	_card.add_theme_stylebox_override("panel", lip_sb)
	add_child(_card)

	var inner_face := PanelContainer.new()
	inner_face.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
	var face_sb := StyleBoxFlat.new()
	face_sb.bg_color = Color("faf1dc")
	face_sb.set_corner_radius_all(40)
	face_sb.content_margin_left = 40
	face_sb.content_margin_right = 40
	face_sb.content_margin_top = 36
	face_sb.content_margin_bottom = 36
	inner_face.add_theme_stylebox_override("panel", face_sb)
	_card.add_child(inner_face)

	var grad_tex := GradientTexture2D.new()
	grad_tex.fill_from = Vector2(0.5, 0.0)
	grad_tex.fill_to = Vector2(0.5, 1.0)
	var grad := Gradient.new()
	grad.set_color(0, Color("faf1dc"))
	grad.set_color(1, Color("f0dfba"))
	grad_tex.gradient = grad

	var grad_rect := TextureRect.new()
	grad_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	grad_rect.texture = grad_tex
	grad_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	grad_rect.stretch_mode = TextureRect.STRETCH_SCALE
	grad_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inner_face.add_child(grad_rect)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 20)
	inner_face.add_child(vbox)

	# Header Row
	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 14)
	vbox.add_child(hdr)

	var title_col := VBoxContainer.new()
	title_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_col.add_theme_constant_override("separation", 8)
	hdr.add_child(title_col)

	var pill_wrap := HBoxContainer.new()
	title_col.add_child(pill_wrap)
	_status_pill = PanelContainer.new()
	pill_wrap.add_child(_status_pill)

	_status_pill_lbl = Label.new()
	_status_pill_lbl.add_theme_font_size_override("font_size", 21)
	_apply_font(_status_pill_lbl, _font_bold)
	_status_pill.add_child(_status_pill_lbl)

	var title_lbl := Label.new()
	title_lbl.text = "Cloud Save"
	title_lbl.add_theme_font_size_override("font_size", 46)
	title_lbl.add_theme_color_override("font_color", Color("232933"))
	_apply_font(title_lbl, _font_black)
	title_col.add_child(title_lbl)

	var close_btn := Button.new()
	close_btn.custom_minimum_size = Vector2(68, 68)
	close_btn.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.text = "×"
	close_btn.add_theme_font_size_override("font_size", 38)
	close_btn.add_theme_color_override("font_color", Color("5f523a"))
	_apply_font(close_btn, _font_bold)
	var csb := StyleBoxFlat.new()
	csb.bg_color = Color(0.545, 0.431, 0.247, 0.14)
	csb.set_corner_radius_all(34)
	close_btn.add_theme_stylebox_override("normal", csb)
	var csbh := csb.duplicate()
	csbh.bg_color = Color(0.545, 0.431, 0.247, 0.24)
	close_btn.add_theme_stylebox_override("hover", csbh)
	close_btn.add_theme_stylebox_override("pressed", csbh)
	close_btn.pressed.connect(hide_modal)
	hdr.add_child(close_btn)

	# Progress Summary Card
	var sum_card := PanelContainer.new()
	var scsb := StyleBoxFlat.new()
	scsb.bg_color = Color(0.545, 0.431, 0.247, 0.10)
	scsb.border_color = Color(0.545, 0.431, 0.247, 0.18)
	scsb.set_border_width_all(2)
	scsb.set_corner_radius_all(24)
	scsb.content_margin_left = 24
	scsb.content_margin_right = 24
	scsb.content_margin_top = 18
	scsb.content_margin_bottom = 18
	sum_card.add_theme_stylebox_override("panel", scsb)
	vbox.add_child(sum_card)

	var sum_col := VBoxContainer.new()
	sum_col.add_theme_constant_override("separation", 8)
	sum_card.add_child(sum_col)

	var sum_h := Label.new()
	sum_h.text = "Google Play Games Progress"
	sum_h.add_theme_font_size_override("font_size", 26)
	sum_h.add_theme_color_override("font_color", Color("232933"))
	_apply_font(sum_h, _font_bold)
	sum_col.add_child(sum_h)

	_summary_lbl = Label.new()
	_summary_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_summary_lbl.custom_minimum_size = Vector2(640.0, 0.0)
	_summary_lbl.add_theme_font_size_override("font_size", 24)
	_summary_lbl.add_theme_color_override("font_color", Color("5f523a"))
	_apply_font(_summary_lbl, _font_medium)
	sum_col.add_child(_summary_lbl)

	_status_note_lbl = Label.new()
	_status_note_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_note_lbl.custom_minimum_size = Vector2(680.0, 0.0)
	_status_note_lbl.add_theme_font_size_override("font_size", 22)
	_status_note_lbl.add_theme_color_override("font_color", Color("6e5226"))
	_apply_font(_status_note_lbl, _font_bold)
	vbox.add_child(_status_note_lbl)

	# Action Buttons
	_sign_in_btn = _make_action_btn("Sign In with Play Games", Color("eab308"), Color("181f2c"), _on_sign_in_pressed)
	vbox.add_child(_sign_in_btn)

	_save_now_btn = _make_action_btn("Save Progress to Cloud", Color("242b35"), Color.WHITE, _on_save_now_pressed)
	vbox.add_child(_save_now_btn)

	_restore_btn = _make_action_btn("Sync / Restore Cloud Save", Color(0.545, 0.431, 0.247, 0.16), Color("232933"), _on_restore_pressed)
	vbox.add_child(_restore_btn)


func _make_action_btn(label_txt: String, bg_col: Color, fg_col: Color, cb: Callable) -> Button:
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(0, 88)
	btn.focus_mode = Control.FOCUS_NONE
	btn.text = label_txt
	btn.add_theme_font_size_override("font_size", 28)
	btn.add_theme_color_override("font_color", fg_col)
	btn.add_theme_color_override("font_hover_color", fg_col)
	btn.add_theme_color_override("font_pressed_color", fg_col)
	btn.add_theme_color_override("font_disabled_color", Color(fg_col.r, fg_col.g, fg_col.b, 0.55))
	_apply_font(btn, _font_bold)

	var sb := StyleBoxFlat.new()
	sb.bg_color = bg_col
	sb.set_corner_radius_all(28)
	btn.add_theme_stylebox_override("normal", sb)
	var sbh := sb.duplicate()
	sbh.bg_color = bg_col.lightened(0.06)
	btn.add_theme_stylebox_override("hover", sbh)
	btn.add_theme_stylebox_override("pressed", sbh)
	var sbd := sb.duplicate()
	sbd.bg_color = Color(bg_col.r, bg_col.g, bg_col.b, 0.45)
	btn.add_theme_stylebox_override("disabled", sbd)
	btn.pressed.connect(cb)
	return btn


func _apply_font(ctrl: Control, f: Font) -> void:
	if ctrl != null and f != null:
		ctrl.add_theme_font_override("font", f)


func _on_cloud_status_changed(_signed_in: bool, _player_name: String, _status_text: String) -> void:
	if visible:
		_refresh_view()


func _refresh_view() -> void:
	var info := SaveManager.get_cloud_summary()
	var signed_in: bool = bool(info.get("signed_in", false))
	var available: bool = bool(info.get("available", false))
	var player_name: String = str(info.get("player_name", ""))
	var status_txt: String = str(info.get("status_text", "Offline"))

	var psb := StyleBoxFlat.new()
	psb.set_corner_radius_all(16)
	psb.content_margin_left = 18
	psb.content_margin_right = 18
	psb.content_margin_top = 7
	psb.content_margin_bottom = 7
	if signed_in:
		psb.bg_color = Color(0.16, 0.56, 0.36, 0.18)
		_status_pill_lbl.text = "SIGNED IN • %s" % (player_name if not player_name.is_empty() else "PLAY GAMES")
		_status_pill_lbl.add_theme_color_override("font_color", Color("166534"))
	else:
		psb.bg_color = Color(0.76, 0.48, 0.12, 0.18)
		_status_pill_lbl.text = "NOT SIGNED IN • OFFLINE"
		_status_pill_lbl.add_theme_color_override("font_color", Color("92400e"))
	_status_pill.add_theme_stylebox_override("panel", psb)

	_summary_lbl.text = "Royal Mate Lv %d  •  Morph Chain Lv %d\nKnight's Tour Lv %d  •  Chess Merge Best %d\nKing's Stand Best %d" % [
		SaveManager.highest_unlocked_level,
		SaveManager.morph_chain_highest_level,
		SaveManager.knights_tour_highest_level,
		SaveManager.chess_merge_best_score,
		SaveManager.kings_stand_best_score,
	]
	_status_note_lbl.text = "Status: %s" % status_txt

	_sign_in_btn.visible = not signed_in
	_sign_in_btn.disabled = not available
	_save_now_btn.visible = signed_in
	_restore_btn.visible = signed_in
	if not available:
		_status_note_lbl.text = "Play Games Cloud Save activates on Google Play Android builds."


func _on_sign_in_pressed() -> void:
	Haptics.tap()
	SaveManager.cloud_sign_in()


func _on_save_now_pressed() -> void:
	Haptics.tap()
	SaveManager.cloud_save_now()


func _on_restore_pressed() -> void:
	Haptics.tap()
	SaveManager.cloud_restore_now()


func _layout_centered() -> Vector2:
	var vp_sz := get_viewport_rect().size
	if vp_sz.x <= 1.0 or vp_sz.y <= 1.0:
		vp_sz = Vector2(1080.0, 1920.0)
	position = Vector2.ZERO
	size = vp_sz
	_backdrop.position = Vector2.ZERO
	_backdrop.size = vp_sz

	var target_w: float = clampf(vp_sz.x - 120.0, 560.0, minf(840.0, vp_sz.x - 56.0))
	_summary_lbl.custom_minimum_size = Vector2(maxf(320.0, target_w - 132.0), 0.0)
	_status_note_lbl.custom_minimum_size = Vector2(maxf(320.0, target_w - 84.0), 0.0)
	_card.custom_minimum_size = Vector2(target_w, 0.0)
	_card.reset_size()
	var fit_sz := _card.get_combined_minimum_size()
	fit_sz.x = target_w
	_card.size = fit_sz
	var target_pos := Vector2(
		(vp_sz.x - fit_sz.x) * 0.5,
		maxf(24.0, (vp_sz.y - fit_sz.y) * 0.5)
	)
	_card.pivot_offset = fit_sz * 0.5
	_card.position = target_pos
	return target_pos


func show_modal() -> void:
	_refresh_view()
	if _anim_tween and _anim_tween.is_valid():
		_anim_tween.kill()

	var target_pos := _layout_centered()
	_backdrop.modulate.a = 0.0
	_card.position = target_pos + Vector2(0.0, 28.0)
	_card.scale = Vector2(0.92, 0.92)
	_card.modulate.a = 0.0
	visible = true

	Haptics.tap()
	_anim_tween = create_tween().set_parallel(true)
	_anim_tween.tween_property(_backdrop, "modulate:a", 1.0, 0.16)
	_anim_tween.tween_property(_card, "position:y", target_pos.y, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_anim_tween.tween_property(_card, "scale", Vector2.ONE, 0.20).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_anim_tween.tween_property(_card, "modulate:a", 1.0, 0.14)


func hide_modal() -> void:
	if not visible:
		return
	if _anim_tween and _anim_tween.is_valid():
		_anim_tween.kill()
	_card.pivot_offset = _card.size * 0.5
	_anim_tween = create_tween().set_parallel(true)
	_anim_tween.tween_property(_backdrop, "modulate:a", 0.0, 0.13)
	_anim_tween.tween_property(_card, "scale", Vector2(0.94, 0.94), 0.13)
	_anim_tween.tween_property(_card, "modulate:a", 0.0, 0.13)
	_anim_tween.chain().tween_callback(func():
		visible = false
		closed.emit()
	)
