class_name PromotionPopup
extends Control

## Compact promotion picker anchored at bottom-center so the 3D board remains unobstructed.

signal piece_chosen(promo_type: int)
signal cancelled

var _panel: PanelContainer
var _hbox: HBoxContainer
var _bottom_offset: float = 112.0
var _anim_tween: Tween


func _ready() -> void:
	visible = false
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP

	# Full-rect click catcher behind the panel (tapping the board cancels promotion)
	var backdrop := Control.new()
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	backdrop.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			visible = false
			cancelled.emit()
	)
	add_child(backdrop)

	# Use top-left positioning with explicit viewport-rect coordinates so it never drifts off-screen
	_panel = PanelContainer.new()
	_panel.set_anchors_preset(Control.PRESET_TOP_LEFT)

	var sb := StyleBoxFlat.new()
	sb.bg_color = TabletopUITheme.OBSIDIAN_FACE
	sb.set_corner_radius_all(32)
	sb.set_content_margin_all(22)
	sb.border_color = TabletopUITheme.GOLD_RIM
	sb.set_border_width_all(3)
	sb.shadow_color = Color(0, 0, 0, 0.42)
	sb.shadow_size = 20
	sb.shadow_offset = Vector2(0, 10)
	_panel.add_theme_stylebox_override("panel", sb)
	add_child(_panel)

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
	_populate_choices(ChessConstants.WHITE)


func _populate_choices(color: int) -> void:
	for ch in _hbox.get_children():
		ch.queue_free()
	var choices: Array[Array] = [
		[ChessConstants.TYPE_QUEEN, ChessConstants.make_piece(color, ChessConstants.TYPE_QUEEN)],
		[ChessConstants.TYPE_ROOK, ChessConstants.make_piece(color, ChessConstants.TYPE_ROOK)],
		[ChessConstants.TYPE_BISHOP, ChessConstants.make_piece(color, ChessConstants.TYPE_BISHOP)],
		[ChessConstants.TYPE_KNIGHT, ChessConstants.make_piece(color, ChessConstants.TYPE_KNIGHT)],
	]
	for item in choices:
		var ptype: int = item[0]
		var pcode: int = item[1]
		var btn := Button.new()
		btn.focus_mode = Control.FOCUS_NONE
		btn.custom_minimum_size = Vector2(150, 162)
		var b_style := StyleBoxFlat.new()
		b_style.bg_color = TabletopUITheme.CREAM_FACE
		b_style.border_color = TabletopUITheme.CREAM_LIP
		b_style.set_border_width_all(2)
		b_style.set_corner_radius_all(22)
		b_style.shadow_color = TabletopUITheme.CREAM_LIP
		b_style.shadow_size = 0
		b_style.shadow_offset = Vector2(0, 6)
		btn.add_theme_stylebox_override("normal", b_style)

		var b_hover := b_style.duplicate()
		b_hover.bg_color = Color("fff5cc")
		b_hover.border_color = TabletopUITheme.GOLD_ACCENT
		btn.add_theme_stylebox_override("hover", b_hover)

		var b_press := b_hover.duplicate()
		b_press.shadow_offset = Vector2(0, 2)
		btn.add_theme_stylebox_override("pressed", b_press)

		btn.resized.connect(func(): btn.pivot_offset = btn.size * 0.5)
		btn.button_down.connect(func(): Haptics.tap())

		var tex_rect := TextureRect.new()
		tex_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
		tex_rect.offset_left = 10
		tex_rect.offset_top = 10
		tex_rect.offset_right = -10
		tex_rect.offset_bottom = -10
		tex_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tex_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tex_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var path := ChessConstants.piece_texture_path(pcode)
		if ResourceLoader.exists(path):
			tex_rect.texture = load(path)
		btn.add_child(tex_rect)

		btn.pressed.connect(func():
			Haptics.capture()
			visible = false
			piece_chosen.emit(ptype)
		)
		_hbox.add_child(btn)


func open_popup_for_color(color: int) -> void:
	_populate_choices(color)
	open_popup()


func set_bottom_margin(margin_px: float) -> void:
	_bottom_offset = maxf(64.0, margin_px)


func open_popup() -> void:
	if _anim_tween and _anim_tween.is_valid():
		_anim_tween.kill()

	var vp_sz := get_viewport_rect().size
	if vp_sz.x <= 1.0 or vp_sz.y <= 1.0:
		vp_sz = Vector2(1080.0, 1920.0)
	position = Vector2.ZERO
	size = vp_sz

	var min_sz := _panel.get_combined_minimum_size()
	_panel.size = min_sz
	var target_x: float = maxf(16.0, (vp_sz.x - min_sz.x) * 0.5)
	var target_y: float = maxf(16.0, vp_sz.y - min_sz.y - _bottom_offset)
	_panel.pivot_offset = min_sz * 0.5
	_panel.position = Vector2(target_x, target_y + 44.0)
	_panel.scale = Vector2(0.90, 0.90)
	_panel.modulate.a = 0.0
	visible = true

	Haptics.tap()
	_anim_tween = create_tween().set_parallel(true)
	_anim_tween.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_anim_tween.tween_property(_panel, "position:y", target_y, 0.22)
	_anim_tween.tween_property(_panel, "scale", Vector2.ONE, 0.20)
	_anim_tween.tween_property(_panel, "modulate:a", 1.0, 0.14)

	var kids := _hbox.get_children()
	for i in range(kids.size()):
		var tile := kids[i] as Control
		if tile != null:
			tile.pivot_offset = Vector2(75, 81)
			tile.scale = Vector2(0.55, 0.55)
			tile.modulate.a = 0.0
			var d := 0.04 + float(i) * 0.045
			var ttw := create_tween().set_parallel(true)
			ttw.tween_property(tile, "scale", Vector2.ONE, 0.22).set_delay(d).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			ttw.tween_property(tile, "modulate:a", 1.0, 0.14).set_delay(d)
