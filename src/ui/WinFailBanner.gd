class_name WinFailBanner
extends Control

## Displays Level Cleared or Out-of-Moves / Stalemate actions cleanly over the portrait UI.

signal next_level_requested
signal undo_requested
signal restart_requested

var _card: PanelContainer
var _title_lbl: Label
var _sub_lbl: Label
var _primary_btn: Button
var _secondary_btn: Button
var _mode: String = "" # "win" | "fail"


func _ready() -> void:
	visible = false
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP

	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0, 0, 0, 0.42)
	add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	_card = PanelContainer.new()
	_card.custom_minimum_size = Vector2(760, 0)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.13, 0.16, 0.21, 0.96)
	sb.set_corner_radius_all(36)
	sb.set_content_margin_all(42)
	sb.border_color = Color(1, 1, 1, 0.18)
	sb.set_border_width_all(3)
	_card.add_theme_stylebox_override("panel", sb)
	center.add_child(_card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 24)
	_card.add_child(vbox)

	_title_lbl = Label.new()
	_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_lbl.add_theme_font_size_override("font_size", 58)
	_title_lbl.add_theme_color_override("font_color", Color.WHITE)
	vbox.add_child(_title_lbl)

	_sub_lbl = Label.new()
	_sub_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_sub_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_sub_lbl.add_theme_font_size_override("font_size", 32)
	_sub_lbl.add_theme_color_override("font_color", Color(0.84, 0.88, 0.94))
	vbox.add_child(_sub_lbl)

	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 8)
	vbox.add_child(spacer)

	_primary_btn = _make_button(Color("22b573"), Color("1c9a61"))
	_primary_btn.pressed.connect(_on_primary_pressed)
	vbox.add_child(_primary_btn)

	_secondary_btn = _make_button(Color(0.26, 0.30, 0.37), Color(0.32, 0.36, 0.44))
	_secondary_btn.pressed.connect(_on_secondary_pressed)
	vbox.add_child(_secondary_btn)


func _make_button(bg: Color, hover_bg: Color) -> Button:
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(0, 108)
	btn.add_theme_font_size_override("font_size", 36)
	btn.add_theme_color_override("font_color", Color.WHITE)

	var n := StyleBoxFlat.new()
	n.bg_color = bg
	n.set_corner_radius_all(26)
	var h := n.duplicate()
	h.bg_color = hover_bg
	btn.add_theme_stylebox_override("normal", n)
	btn.add_theme_stylebox_override("hover", h)
	btn.add_theme_stylebox_override("pressed", h)
	return btn


func show_win(level_num: int, moves_used: int) -> void:
	_mode = "win"
	_title_lbl.text = "Checkmate!"
	_title_lbl.add_theme_color_override("font_color", Color("7dffb3"))
	_sub_lbl.text = "Level %d cleared in %d %s" % [level_num, moves_used, "move" if moves_used == 1 else "moves"]
	_primary_btn.text = "Next Level"
	_secondary_btn.text = "Replay Level"
	_animate_open()


func show_fail(reason: String, can_undo: bool) -> void:
	_mode = "fail"
	_title_lbl.text = reason
	_title_lbl.add_theme_color_override("font_color", Color("ff8080"))
	_sub_lbl.text = "No mate delivered within the move limit."
	_primary_btn.text = "Undo Last Move"
	_primary_btn.visible = can_undo
	_secondary_btn.text = "Restart Level"
	_animate_open()


func _animate_open() -> void:
	visible = true
	_card.pivot_offset = _card.size * 0.5
	_card.scale = Vector2(0.88, 0.88)
	_card.modulate.a = 0.0
	var tw := create_tween().set_parallel(true)
	tw.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(_card, "scale", Vector2.ONE, 0.24)
	tw.tween_property(_card, "modulate:a", 1.0, 0.18)


func _on_primary_pressed() -> void:
	visible = false
	if _mode == "win":
		next_level_requested.emit()
	else:
		undo_requested.emit()


func _on_secondary_pressed() -> void:
	visible = false
	restart_requested.emit()
