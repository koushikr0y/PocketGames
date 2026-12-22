class_name HowToPlayPopup
extends Control

## Cream-and-maple centered "How to Play" modal matching Pocket King's Hero card aesthetic.
## Supports game-specific rules cleanly whether set_rules() is called before or after add_child().

signal closed

const FONT_BLACK_PATH := "res://assets/fonts/Outfit-Black.ttf"
const FONT_BOLD_PATH := "res://assets/fonts/Outfit-Bold.ttf"
const FONT_MED_PATH := "res://assets/fonts/Outfit-Medium.ttf"

var _font_black: Font
var _font_bold: Font
var _font_medium: Font

var _backdrop: ColorRect
var _card: PanelContainer
var _title_lbl: Label
var _tag_lbl: Label
var _tag_pill: PanelContainer
var _steps_box: VBoxContainer
var _ok_btn: Button
var _anim_tween: Tween

var _pending_title: String = "How to Play"
var _pending_tag: String = ""
var _pending_steps: Array = [
	["1", "Checkmate in N", "Trap the Black King before Moves Left reaches 0."],
	["2", "Tap to Move", "Tap a piece to see legal moves, then tap a dot."],
	["3", "Hint & Undo", "Tap Hint once for the piece, twice for the move."],
]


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

	_backdrop = ColorRect.new()
	_backdrop.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_backdrop.color = Color(0.03, 0.05, 0.08, 0.62)
	_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	_backdrop.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			hide_modal()
	)
	add_child(_backdrop)

	# Outer 3D Maple Lip matching Pocket King's Hero Card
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

	# Warm vertical ivory gradient inside the clipped face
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
	vbox.add_theme_constant_override("separation", 24)
	inner_face.add_child(vbox)

	# Header Row: Game Tag + Title on left, circular '×' close on right
	var header_row := HBoxContainer.new()
	header_row.add_theme_constant_override("separation", 16)
	header_row.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_child(header_row)

	var title_col := VBoxContainer.new()
	title_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_col.add_theme_constant_override("separation", 8)
	header_row.add_child(title_col)

	var tag_wrap := HBoxContainer.new()
	title_col.add_child(tag_wrap)

	_tag_pill = PanelContainer.new()
	_tag_pill.visible = false
	var tsb := StyleBoxFlat.new()
	tsb.bg_color = Color(0.545, 0.431, 0.247, 0.16)
	tsb.set_corner_radius_all(16)
	tsb.content_margin_left = 16
	tsb.content_margin_right = 16
	tsb.content_margin_top = 4
	tsb.content_margin_bottom = 4
	_tag_pill.add_theme_stylebox_override("panel", tsb)
	tag_wrap.add_child(_tag_pill)

	_tag_lbl = Label.new()
	_tag_lbl.add_theme_font_size_override("font_size", 20)
	_tag_lbl.add_theme_color_override("font_color", Color("6e5226"))
	_apply_font(_tag_lbl, _font_bold)
	_tag_pill.add_child(_tag_lbl)

	_title_lbl = Label.new()
	_title_lbl.add_theme_font_size_override("font_size", 46)
	_title_lbl.add_theme_color_override("font_color", Color("232933"))
	_apply_font(_title_lbl, _font_black)
	title_col.add_child(_title_lbl)

	var close_btn := Button.new()
	close_btn.text = "×"
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.custom_minimum_size = Vector2(72, 72)
	close_btn.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	close_btn.add_theme_font_size_override("font_size", 38)
	close_btn.add_theme_color_override("font_color", Color("232933"))
	close_btn.add_theme_color_override("font_hover_color", Color("11151b"))
	close_btn.add_theme_color_override("font_pressed_color", Color("11151b"))
	_apply_font(close_btn, _font_bold)
	var csb := StyleBoxFlat.new()
	csb.bg_color = Color(0.14, 0.17, 0.21, 0.10)
	csb.set_corner_radius_all(36)
	close_btn.add_theme_stylebox_override("normal", csb)
	var csb_h := csb.duplicate()
	csb_h.bg_color = Color(0.14, 0.17, 0.21, 0.18)
	close_btn.add_theme_stylebox_override("hover", csb_h)
	close_btn.add_theme_stylebox_override("pressed", csb_h)
	close_btn.pressed.connect(hide_modal)
	header_row.add_child(close_btn)

	_steps_box = VBoxContainer.new()
	_steps_box.add_theme_constant_override("separation", 14)
	vbox.add_child(_steps_box)

	# Full-Width Chunky Dark 3D 'Got it' Button matching Hub CTA
	var cta_holder := Control.new()
	cta_holder.custom_minimum_size = Vector2(0, 102)
	vbox.add_child(cta_holder)

	var cta_lip := Panel.new()
	cta_lip.set_anchors_preset(Control.PRESET_FULL_RECT)
	cta_lip.offset_top = 8
	cta_lip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var cl_sb := StyleBoxFlat.new()
	cl_sb.bg_color = Color("11151b")
	cl_sb.set_corner_radius_all(28)
	cta_lip.add_theme_stylebox_override("panel", cl_sb)
	cta_holder.add_child(cta_lip)

	_ok_btn = Button.new()
	_ok_btn.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ok_btn.offset_bottom = -8
	_ok_btn.text = "Got it"
	_ok_btn.focus_mode = Control.FOCUS_NONE
	_ok_btn.add_theme_font_size_override("font_size", 30)
	_ok_btn.add_theme_color_override("font_color", Color.WHITE)
	_ok_btn.add_theme_color_override("font_hover_color", Color.WHITE)
	_ok_btn.add_theme_color_override("font_pressed_color", Color.WHITE)
	_apply_font(_ok_btn, _font_bold)

	var ok_sb := StyleBoxFlat.new()
	ok_sb.bg_color = Color("242b35")
	ok_sb.set_corner_radius_all(28)
	_ok_btn.add_theme_stylebox_override("normal", ok_sb)
	var ok_h := ok_sb.duplicate()
	ok_h.bg_color = Color("2e3744")
	_ok_btn.add_theme_stylebox_override("hover", ok_h)
	var ok_p := ok_sb.duplicate()
	ok_p.bg_color = Color("1b2129")
	_ok_btn.add_theme_stylebox_override("pressed", ok_p)

	_ok_btn.button_down.connect(func():
		Haptics.tap()
		var tw := create_tween()
		tw.tween_property(_ok_btn, "position:y", 5.0, 0.05)
	)
	_ok_btn.button_up.connect(func():
		var tw := create_tween()
		tw.tween_property(_ok_btn, "position:y", 0.0, 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	)
	_ok_btn.pressed.connect(hide_modal)
	cta_holder.add_child(_ok_btn)

	_apply_pending_rules()

	get_tree().root.size_changed.connect(func():
		if visible:
			_layout_centered()
	)


func _apply_font(ctrl: Control, f: Font) -> void:
	if ctrl != null and f != null:
		ctrl.add_theme_font_override("font", f)


func set_rules(title_txt: String, steps: Array, tag_txt: String = "") -> void:
	_pending_title = title_txt
	_pending_tag = tag_txt
	_pending_steps = steps.duplicate(true)
	if is_inside_tree() and _steps_box != null:
		_apply_pending_rules()


func _apply_pending_rules() -> void:
	if _title_lbl != null:
		_title_lbl.text = _pending_title
	if _tag_pill != null and _tag_lbl != null:
		_tag_pill.visible = not _pending_tag.is_empty()
		_tag_lbl.text = _pending_tag
	if _steps_box == null:
		return
	for c in _steps_box.get_children():
		c.queue_free()
	for s in _pending_steps:
		if s is Array and s.size() >= 3:
			_steps_box.add_child(_make_step_row(str(s[0]), str(s[1]), str(s[2])))


func _make_step_row(num_txt: String, heading: String, body: String) -> Control:
	var card := PanelContainer.new()
	var csb := StyleBoxFlat.new()
	csb.bg_color = Color(0.545, 0.431, 0.247, 0.10)
	csb.border_color = Color(0.545, 0.431, 0.247, 0.16)
	csb.set_border_width_all(2)
	csb.set_corner_radius_all(24)
	csb.content_margin_left = 20
	csb.content_margin_right = 20
	csb.content_margin_top = 16
	csb.content_margin_bottom = 16
	card.add_theme_stylebox_override("panel", csb)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)
	card.add_child(row)

	var badge := PanelContainer.new()
	badge.custom_minimum_size = Vector2(56, 56)
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var bsb := StyleBoxFlat.new()
	bsb.bg_color = Color("8b6e3f")
	bsb.set_corner_radius_all(18)
	badge.add_theme_stylebox_override("panel", bsb)
	row.add_child(badge)

	var num_lbl := Label.new()
	num_lbl.text = num_txt
	num_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	num_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	num_lbl.add_theme_font_size_override("font_size", 28)
	num_lbl.add_theme_color_override("font_color", Color.WHITE)
	_apply_font(num_lbl, _font_black)
	badge.add_child(num_lbl)

	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 2)
	row.add_child(col)

	var h_lbl := Label.new()
	h_lbl.text = heading
	h_lbl.add_theme_font_size_override("font_size", 28)
	h_lbl.add_theme_color_override("font_color", Color("232933"))
	_apply_font(h_lbl, _font_bold)
	col.add_child(h_lbl)

	var b_lbl := Label.new()
	b_lbl.text = body
	b_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b_lbl.custom_minimum_size = Vector2(540.0, 0.0)
	b_lbl.add_theme_font_size_override("font_size", 24)
	b_lbl.add_theme_color_override("font_color", Color("5f523a"))
	_apply_font(b_lbl, _font_medium)
	col.add_child(b_lbl)

	return card


func _layout_centered() -> Vector2:
	var vp_sz := get_viewport_rect().size
	if vp_sz.x <= 1.0 or vp_sz.y <= 1.0:
		vp_sz = Vector2(1080.0, 1920.0)
	position = Vector2.ZERO
	size = vp_sz
	_backdrop.position = Vector2.ZERO
	_backdrop.size = vp_sz

	var target_w: float = clampf(vp_sz.x - 120.0, 560.0, minf(840.0, vp_sz.x - 56.0))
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

	if _steps_box != null:
		var rows := _steps_box.get_children()
		for i in range(rows.size()):
			var r := rows[i] as Control
			if r != null:
				r.modulate.a = 0.0
				r.pivot_offset = r.size * 0.5
				r.scale = Vector2(0.92, 0.92)
				var d := 0.08 + float(i) * 0.055
				var rtw := create_tween().set_parallel(true)
				rtw.tween_property(r, "modulate:a", 1.0, 0.18).set_delay(d)
				rtw.tween_property(r, "scale", Vector2.ONE, 0.22).set_delay(d).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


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
