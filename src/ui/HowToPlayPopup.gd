class_name HowToPlayPopup
extends Control

## Minimalistic centered "How to Play" modal matching Pocket King's clean UI style.

signal closed

var _backdrop: ColorRect
var _card: PanelContainer
var _title_lbl: Label
var _steps_box: VBoxContainer
var _anim_tween: Tween


func _ready() -> void:
	visible = false
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	mouse_filter = Control.MOUSE_FILTER_STOP

	_backdrop = ColorRect.new()
	_backdrop.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_backdrop.color = Color(0.04, 0.06, 0.09, 0.62)
	_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	_backdrop.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			hide_modal()
	)
	add_child(_backdrop)

	# Explicit viewport-rect positioning keeps the card dead-center at all resolutions
	_card = PanelContainer.new()
	_card.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_card.custom_minimum_size = Vector2(740, 0)
	_card.mouse_filter = Control.MOUSE_FILTER_STOP

	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.11, 0.14, 0.19, 0.96)
	sb.set_corner_radius_all(32)
	sb.set_content_margin_all(38)
	sb.border_color = Color(1.0, 1.0, 1.0, 0.18)
	sb.set_border_width_all(2)
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.40)
	sb.shadow_size = 20
	_card.add_theme_stylebox_override("panel", sb)
	add_child(_card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 24)
	_card.add_child(vbox)

	_title_lbl = Label.new()
	_title_lbl.text = "How to Play"
	_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_lbl.add_theme_font_size_override("font_size", 46)
	_title_lbl.add_theme_color_override("font_color", Color.WHITE)
	vbox.add_child(_title_lbl)

	var divider := ColorRect.new()
	divider.custom_minimum_size = Vector2(0, 2)
	divider.color = Color(1.0, 1.0, 1.0, 0.10)
	vbox.add_child(divider)

	_steps_box = VBoxContainer.new()
	_steps_box.add_theme_constant_override("separation", 22)
	vbox.add_child(_steps_box)

	set_rules("How to Play", [
		["1", "Checkmate in N", "Trap the Black King before\nMoves Left reaches 0."],
		["2", "Tap to Move", "Tap a piece to see legal moves,\nthen tap a destination dot."],
		["3", "Hint & Undo", "Tap Hint once for the piece, twice\nfor the move. Undo anytime."],
	])

	var ok_btn := Button.new()
	ok_btn.text = "Got it"
	ok_btn.focus_mode = Control.FOCUS_NONE
	ok_btn.custom_minimum_size = Vector2(0, 88)
	ok_btn.add_theme_font_size_override("font_size", 32)
	ok_btn.add_theme_color_override("font_color", Color(0.11, 0.14, 0.19))
	ok_btn.add_theme_color_override("font_hover_color", Color(0.11, 0.14, 0.19))
	ok_btn.add_theme_color_override("font_pressed_color", Color(0.11, 0.14, 0.19))

	var btn_sb := StyleBoxFlat.new()
	btn_sb.bg_color = Color(0.96, 0.93, 0.85, 1.0)
	btn_sb.set_corner_radius_all(26)
	ok_btn.add_theme_stylebox_override("normal", btn_sb)

	var btn_hover := btn_sb.duplicate()
	btn_hover.bg_color = Color(1.0, 0.97, 0.90, 1.0)
	ok_btn.add_theme_stylebox_override("hover", btn_hover)
	ok_btn.add_theme_stylebox_override("pressed", btn_hover)
	ok_btn.pressed.connect(hide_modal)
	vbox.add_child(ok_btn)

	get_tree().root.size_changed.connect(func():
		if visible:
			_layout_centered()
	)


func set_rules(title_txt: String, steps: Array) -> void:
	if _title_lbl != null:
		_title_lbl.text = title_txt
	if _steps_box == null:
		return
	for c in _steps_box.get_children():
		c.queue_free()
	for s in steps:
		if s is Array and s.size() >= 3:
			_steps_box.add_child(_make_step_row(str(s[0]), str(s[1]), str(s[2])))


func _make_step_row(num_txt: String, heading: String, body: String) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 20)

	var badge := PanelContainer.new()
	badge.custom_minimum_size = Vector2(64, 64)
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var bsb := StyleBoxFlat.new()
	bsb.bg_color = Color(1.0, 1.0, 1.0, 0.10)
	bsb.set_corner_radius_all(20)
	badge.add_theme_stylebox_override("panel", bsb)
	row.add_child(badge)

	var num_lbl := Label.new()
	num_lbl.text = num_txt
	num_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	num_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	num_lbl.add_theme_font_size_override("font_size", 30)
	num_lbl.add_theme_color_override("font_color", Color(0.96, 0.93, 0.85))
	badge.add_child(num_lbl)

	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 2)
	row.add_child(col)

	var h_lbl := Label.new()
	h_lbl.text = heading
	h_lbl.add_theme_font_size_override("font_size", 30)
	h_lbl.add_theme_color_override("font_color", Color.WHITE)
	col.add_child(h_lbl)

	var b_lbl := Label.new()
	b_lbl.text = body
	b_lbl.add_theme_font_size_override("font_size", 25)
	b_lbl.add_theme_color_override("font_color", Color(0.78, 0.83, 0.89, 0.90))
	col.add_child(b_lbl)

	return row


func _layout_centered() -> Vector2:
	var vp_sz := get_viewport_rect().size
	if vp_sz.x <= 1.0 or vp_sz.y <= 1.0:
		vp_sz = Vector2(1080.0, 1920.0)
	position = Vector2.ZERO
	size = vp_sz
	_backdrop.position = Vector2.ZERO
	_backdrop.size = vp_sz

	var min_sz := _card.get_combined_minimum_size()
	var target_w: float = clampf(maxf(min_sz.x, vp_sz.x - 140.0), 540.0, minf(760.0, vp_sz.x - 48.0))
	min_sz.x = target_w
	_card.custom_minimum_size = Vector2(target_w, 0.0)
	_card.size = min_sz
	var target_pos := Vector2(
		(vp_sz.x - min_sz.x) * 0.5,
		maxf(24.0, (vp_sz.y - min_sz.y) * 0.5)
	)
	_card.pivot_offset = min_sz * 0.5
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
