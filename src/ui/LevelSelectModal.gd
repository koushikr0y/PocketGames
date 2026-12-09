class_name LevelSelectModal
extends Control

## Scrollable portrait level grid showing all unlocked levels and completion status.

signal level_chosen(level_num: int)
signal closed

var _grid: GridContainer
var _scroll: ScrollContainer
var _info_lbl: Label


func _ready() -> void:
	visible = false
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP

	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.08, 0.10, 0.14, 0.94)
	add_child(bg)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 48)
	margin.add_theme_constant_override("margin_right", 48)
	margin.add_theme_constant_override("margin_top", 80)
	margin.add_theme_constant_override("margin_bottom", 60)
	add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 28)
	margin.add_child(vbox)

	# Header bar
	var header := HBoxContainer.new()
	vbox.add_child(header)

	var close_btn := Button.new()
	close_btn.text = "← Back"
	close_btn.custom_minimum_size = Vector2(180, 88)
	close_btn.add_theme_font_size_override("font_size", 34)
	close_btn.add_theme_color_override("font_color", Color.WHITE)
	var cb_style := StyleBoxFlat.new()
	cb_style.bg_color = Color(1, 1, 1, 0.12)
	cb_style.set_corner_radius_all(24)
	close_btn.add_theme_stylebox_override("normal", cb_style)
	close_btn.pressed.connect(func():
		visible = false
		closed.emit()
	)
	header.add_child(close_btn)

	var title := Label.new()
	title.text = "Levels"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 48)
	title.add_theme_color_override("font_color", Color.WHITE)
	header.add_child(title)

	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(180, 0)
	header.add_child(spacer)

	_info_lbl = Label.new()
	_info_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_info_lbl.add_theme_font_size_override("font_size", 28)
	_info_lbl.add_theme_color_override("font_color", Color(0.75, 0.82, 0.90))
	vbox.add_child(_info_lbl)

	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(_scroll)

	_grid = GridContainer.new()
	_grid.columns = 4
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.add_theme_constant_override("h_separation", 20)
	_grid.add_theme_constant_override("v_separation", 20)
	_scroll.add_child(_grid)


func open_modal() -> void:
	for child in _grid.get_children():
		child.queue_free()

	var unlocked: int = SaveManager.highest_unlocked_level
	var cur: int = SaveManager.current_level
	_info_lbl.text = "Endless Mode • Unlocked up to Level %d" % unlocked

	# Show all unlocked levels plus 4 locked teaser slots ahead
	var display_count: int = unlocked + 4
	for lv in range(1, display_count + 1):
		var is_unlocked: bool = (lv <= unlocked)
		var is_completed: bool = SaveManager.is_level_completed(lv)
		var is_current: bool = (lv == cur)

		var btn := Button.new()
		btn.custom_minimum_size = Vector2(0, 150)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.disabled = not is_unlocked

		var sb := StyleBoxFlat.new()
		sb.set_corner_radius_all(26)
		if not is_unlocked:
			sb.bg_color = Color(1, 1, 1, 0.06)
			btn.text = "%d\n🔒" % lv
			btn.add_theme_color_override("font_disabled_color", Color(1, 1, 1, 0.30))
		elif is_current:
			sb.bg_color = Color("e8b948")
			sb.border_color = Color.WHITE
			sb.set_border_width_all(4)
			btn.text = "%d\n★" % lv
			btn.add_theme_color_override("font_color", Color(0.12, 0.12, 0.12))
		elif is_completed:
			sb.bg_color = Color("2e7569")
			btn.text = "%d\n✓" % lv
			btn.add_theme_color_override("font_color", Color.WHITE)
		else:
			sb.bg_color = Color("396b8c")
			btn.text = "%d" % lv
			btn.add_theme_color_override("font_color", Color.WHITE)

		btn.add_theme_stylebox_override("normal", sb)
		btn.add_theme_stylebox_override("disabled", sb)
		var h_sb := sb.duplicate()
		h_sb.bg_color = sb.bg_color.lightened(0.12)
		btn.add_theme_stylebox_override("hover", h_sb)
		btn.add_theme_stylebox_override("pressed", h_sb)
		btn.add_theme_font_size_override("font_size", 34)

		if is_unlocked:
			btn.pressed.connect(func():
				visible = false
				level_chosen.emit(lv)
			)
		_grid.add_child(btn)

	visible = true
