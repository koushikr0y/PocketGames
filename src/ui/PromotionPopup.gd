class_name PromotionPopup
extends Control

## Compact promotion picker docked cleanly over the bottom space so the 3D board stays completely visible.

signal piece_chosen(promo_type: int)
signal cancelled

var _panel: PanelContainer
var _hbox: HBoxContainer


func _ready() -> void:
	visible = false
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP

	# Dock over the bottom empty space below the 3D board (no dark dim obscuring the board)
	var layout := VBoxContainer.new()
	layout.set_anchors_preset(Control.PRESET_FULL_RECT)
	layout.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(layout)

	var top_spacer := Control.new()
	top_spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	top_spacer.mouse_filter = Control.MOUSE_FILTER_STOP
	top_spacer.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			visible = false
			cancelled.emit()
	)
	layout.add_child(top_spacer)

	var bottom_margin := MarginContainer.new()
	bottom_margin.add_theme_constant_override("margin_left", 40)
	bottom_margin.add_theme_constant_override("margin_right", 40)
	bottom_margin.add_theme_constant_override("margin_bottom", 48)
	layout.add_child(bottom_margin)

	var center := CenterContainer.new()
	bottom_margin.add_child(center)

	_panel = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.11, 0.14, 0.19, 0.94)
	sb.set_corner_radius_all(30)
	sb.set_content_margin_all(22)
	sb.border_color = Color(1, 1, 1, 0.24)
	sb.set_border_width_all(3)
	sb.shadow_color = Color(0, 0, 0, 0.35)
	sb.shadow_size = 16
	_panel.add_theme_stylebox_override("panel", sb)
	center.add_child(_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 14)
	_panel.add_child(vbox)

	var title := Label.new()
	title.text = "Promote Pawn"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 32)
	title.add_theme_color_override("font_color", Color.WHITE)
	vbox.add_child(title)

	_hbox = HBoxContainer.new()
	_hbox.add_theme_constant_override("separation", 18)
	vbox.add_child(_hbox)

	var choices: Array[Array] = [
		[ChessConstants.TYPE_QUEEN, ChessConstants.W_QUEEN],
		[ChessConstants.TYPE_ROOK, ChessConstants.W_ROOK],
		[ChessConstants.TYPE_BISHOP, ChessConstants.W_BISHOP],
		[ChessConstants.TYPE_KNIGHT, ChessConstants.W_KNIGHT],
	]
	for item in choices:
		var ptype: int = item[0]
		var pcode: int = item[1]
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(150, 162)
		var b_style := StyleBoxFlat.new()
		b_style.bg_color = Color(0.96, 0.92, 0.84, 1.0)
		b_style.set_corner_radius_all(22)
		btn.add_theme_stylebox_override("normal", b_style)

		var b_hover := b_style.duplicate()
		b_hover.bg_color = Color(1.0, 0.96, 0.76, 1.0)
		btn.add_theme_stylebox_override("hover", b_hover)
		btn.add_theme_stylebox_override("pressed", b_hover)

		var tex_rect := TextureRect.new()
		tex_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
		tex_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tex_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tex_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var path := ChessConstants.piece_texture_path(pcode)
		if ResourceLoader.exists(path):
			tex_rect.texture = load(path)
		btn.add_child(tex_rect)

		btn.pressed.connect(func():
			visible = false
			piece_chosen.emit(ptype)
		)
		_hbox.add_child(btn)


func open_popup() -> void:
	visible = true
	_panel.pivot_offset = _panel.size * 0.5
	_panel.scale = Vector2(0.92, 0.92)
	_panel.modulate.a = 0.0
	var tw := create_tween().set_parallel(true)
	tw.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(_panel, "scale", Vector2.ONE, 0.18)
	tw.tween_property(_panel, "modulate:a", 1.0, 0.14)
