class_name CircleIconButton
extends Button

## Crisp vector-drawn circular/icon button matching Pocket Chess UI icons.

enum IconKind { GRID, HINT, UNDO, RESTART, SOUND_ON, SOUND_OFF, HELP, CLOUD }

@export var icon_kind: IconKind = IconKind.HINT
@export var circle_mode: bool = true
var badge_color: Color = Color(0.0, 0.0, 0.0, 0.0)

var _bg_normal: Color = Color.WHITE
var _bg_disabled: Color = Color(1.0, 1.0, 1.0, 0.42)
var _fg_normal: Color = Color(0.14, 0.16, 0.19)
var _fg_disabled: Color = Color(0.25, 0.28, 0.32, 0.55)


var _press_tween: Tween
var _press_depth: float = 0.0
var _pulse_t: float = 0.0


func _ready() -> void:
	flat = true
	focus_mode = Control.FOCUS_NONE
	text = ""
	if custom_minimum_size == Vector2.ZERO:
		if circle_mode:
			custom_minimum_size = Vector2(188, 188)
		else:
			custom_minimum_size = Vector2(106, 106)
	pivot_offset = custom_minimum_size * 0.5
	resized.connect(func(): pivot_offset = size * 0.5)
	button_down.connect(_on_btn_down)
	button_up.connect(_on_btn_up)


func _process(delta: float) -> void:
	if circle_mode and icon_kind == IconKind.HINT and not disabled:
		_pulse_t += delta
		queue_redraw()


func _on_btn_down() -> void:
	if disabled:
		return
	Haptics.tap()
	if _press_tween and _press_tween.is_valid():
		_press_tween.kill()
	pivot_offset = size * 0.5
	_press_depth = 1.0
	queue_redraw()
	_press_tween = create_tween()
	_press_tween.tween_property(self, "scale", Vector2(0.88, 0.88), 0.06).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func _on_btn_up() -> void:
	if _press_tween and _press_tween.is_valid():
		_press_tween.kill()
	pivot_offset = size * 0.5
	_press_depth = 0.0
	queue_redraw()
	_press_tween = create_tween().set_parallel(true)
	_press_tween.tween_property(self, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if not disabled:
		if icon_kind == IconKind.RESTART:
			rotation_degrees = -16.0
			_press_tween.tween_property(self, "rotation_degrees", 0.0, 0.24).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		elif icon_kind == IconKind.UNDO:
			rotation_degrees = 10.0
			_press_tween.tween_property(self, "rotation_degrees", 0.0, 0.20).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_ENTER or what == NOTIFICATION_MOUSE_EXIT:
		queue_redraw()


func _draw() -> void:
	var center := size * 0.5
	var r: float = minf(size.x, size.y) * 0.46

	if circle_mode:
		# Soft hint readiness pulse halo
		if icon_kind == IconKind.HINT and not disabled:
			var pulse_a := 0.10 + 0.08 * sin(_pulse_t * 3.4)
			draw_arc(center, r + 4.0 + 2.5 * sin(_pulse_t * 3.4), 0.0, TAU, 36, Color(1.0, 0.90, 0.55, pulse_a), 4.0, true)
		# Drop shadow compresses cleanly when pressed
		var sh_y: float = lerpf(7.0, 2.0, _press_depth)
		draw_circle(center + Vector2(0, sh_y), r, Color(0, 0, 0, 0.24))
		var bg: Color = _bg_disabled if disabled else _bg_normal
		if not disabled and is_hovered():
			bg = bg.darkened(0.06)
		draw_circle(center + Vector2(0, _press_depth * 3.0), r, bg)
	else:
		# Subtle translucent pill circle behind top-bar icons for clear tap target & visibility
		var top_bg := Color(0, 0, 0, 0.28 if is_hovered() else 0.18)
		draw_circle(center, r * 0.92, top_bg)

	var fg: Color
	if circle_mode:
		fg = _fg_disabled if disabled else _fg_normal
	else:
		fg = Color(1, 1, 1, 0.45 if disabled else 0.96)

	var draw_c := center + (Vector2(0, _press_depth * 3.0) if circle_mode else Vector2.ZERO)
	var stroke_scale: float = clampf(r / 76.0, 0.62, 1.15)
	match icon_kind:
		IconKind.GRID:
			_draw_grid(draw_c, r * 0.58, fg)
		IconKind.HINT:
			_draw_lightbulb(draw_c, r * 0.60, fg, stroke_scale)
		IconKind.UNDO:
			_draw_undo(draw_c, r * 0.48, fg, stroke_scale)
		IconKind.RESTART:
			_draw_restart(draw_c, r * 0.52, fg, stroke_scale)
		IconKind.SOUND_ON:
			_draw_sound(draw_c, r * 0.54, fg, true, stroke_scale)
		IconKind.SOUND_OFF:
			_draw_sound(draw_c, r * 0.54, fg, false, stroke_scale)
		IconKind.HELP:
			_draw_help(draw_c, r * 0.54, fg, stroke_scale)
		IconKind.CLOUD:
			_draw_cloud(draw_c, r * 0.56, fg, stroke_scale)

	if badge_color.a > 0.01:
		var badge_pos := center + Vector2(r * 0.68, r * 0.68) + (Vector2(0, _press_depth * 3.0) if circle_mode else Vector2.ZERO)
		draw_circle(badge_pos, maxf(9.0, r * 0.25), Color.WHITE)
		draw_circle(badge_pos, maxf(6.2, r * 0.175), badge_color)


func _draw_grid(c: Vector2, half: float, col: Color) -> void:
	var dot_r: float = half * 0.19
	var step: float = half * 0.72
	for gy in range(-1, 2):
		for gx in range(-1, 2):
			draw_circle(c + Vector2(float(gx) * step, float(gy) * step), dot_r, col)


func _draw_lightbulb(c: Vector2, s: float, col: Color, sw: float = 1.0) -> void:
	var bulb_c := c + Vector2(0, -s * 0.08)
	var bulb_r: float = s * 0.46
	draw_arc(bulb_c, bulb_r, 0.0, TAU, 32, col, 6.2 * sw, true)
	# Base cap
	var base_rect := Rect2(c + Vector2(-s * 0.24, s * 0.40), Vector2(s * 0.48, s * 0.22))
	draw_rect(base_rect, col)
	# Rays
	for i in range(7):
		var ang: float = deg_to_rad(-210.0 + float(i) * 40.0)
		var dir := Vector2(cos(ang), sin(ang))
		draw_line(bulb_c + dir * (bulb_r + 7.0 * sw), bulb_c + dir * (bulb_r + 17.0 * sw), col, 5.2 * sw, true)


func _draw_undo(c: Vector2, s: float, col: Color, sw: float = 1.0) -> void:
	var arc_c := c + Vector2(s * 0.10, s * 0.14)
	draw_arc(arc_c, s * 0.78, deg_to_rad(-115.0), deg_to_rad(85.0), 28, col, 7.2 * sw, true)
	# Horizontal top connector + arrow head pointing left
	var top_pt := arc_c + Vector2(0.0, -s * 0.78)
	var tip := top_pt + Vector2(-s * 0.68, 0.0)
	draw_line(top_pt, tip + Vector2(7.0 * sw, 0.0), col, 7.2 * sw, true)
	draw_line(tip, tip + Vector2(s * 0.36, -s * 0.30), col, 7.2 * sw, true)
	draw_line(tip, tip + Vector2(s * 0.36, s * 0.30), col, 7.2 * sw, true)


func _draw_restart(c: Vector2, s: float, col: Color, sw: float = 1.0) -> void:
	draw_arc(c, s * 0.72, deg_to_rad(-45.0), deg_to_rad(250.0), 28, col, 6.4 * sw, true)
	var end_ang := deg_to_rad(-45.0)
	var tip := c + Vector2(cos(end_ang), sin(end_ang)) * (s * 0.72)
	draw_line(tip, tip + Vector2(-s * 0.36, -s * 0.08), col, 6.4 * sw, true)
	draw_line(tip, tip + Vector2(s * 0.08, -s * 0.36), col, 6.4 * sw, true)


func _draw_sound(c: Vector2, s: float, col: Color, enabled: bool, sw: float = 1.0) -> void:
	var poly := PackedVector2Array([
		c + Vector2(-s * 0.55, -s * 0.22),
		c + Vector2(-s * 0.22, -s * 0.22),
		c + Vector2(s * 0.14, -s * 0.52),
		c + Vector2(s * 0.14, s * 0.52),
		c + Vector2(-s * 0.22, s * 0.22),
		c + Vector2(-s * 0.55, s * 0.22),
	])
	draw_colored_polygon(poly, col)
	if enabled:
		draw_arc(c + Vector2(s * 0.18, 0.0), s * 0.35, deg_to_rad(-50.0), deg_to_rad(50.0), 14, col, 5.2 * sw, true)
		draw_arc(c + Vector2(s * 0.18, 0.0), s * 0.62, deg_to_rad(-50.0), deg_to_rad(50.0), 16, col, 5.2 * sw, true)
	else:
		draw_line(c + Vector2(s * 0.32, -s * 0.30), c + Vector2(s * 0.75, s * 0.30), col, 5.8 * sw, true)
		draw_line(c + Vector2(s * 0.75, -s * 0.30), c + Vector2(s * 0.32, s * 0.30), col, 5.8 * sw, true)


func _draw_help(c: Vector2, s: float, col: Color, sw: float = 1.0) -> void:
	var hook_c := c + Vector2(0.0, -s * 0.26)
	var hook_r: float = s * 0.38
	draw_arc(hook_c, hook_r, deg_to_rad(-195.0), deg_to_rad(78.0), 22, col, 6.4 * sw, true)
	var arc_end := hook_c + Vector2(cos(deg_to_rad(78.0)), sin(deg_to_rad(78.0))) * hook_r
	var stem_top := c + Vector2(0.0, s * 0.14)
	draw_line(arc_end, stem_top, col, 6.4 * sw, true)
	draw_line(stem_top, c + Vector2(0.0, s * 0.34), col, 6.4 * sw, true)
	draw_circle(c + Vector2(0.0, s * 0.64), 4.6 * sw, col)


func _draw_cloud(c: Vector2, s: float, col: Color, sw: float = 1.0) -> void:
	# Rounded vector cloud silhouette with crisp up-sync arrow inside
	var base_y: float = c.y + s * 0.30
	draw_circle(c + Vector2(-s * 0.38, s * 0.02), s * 0.34, col)
	draw_circle(c + Vector2(-s * 0.04, -s * 0.20), s * 0.44, col)
	draw_circle(c + Vector2(s * 0.40, s * 0.06), s * 0.30, col)
	draw_rect(Rect2(Vector2(c.x - s * 0.38, base_y - s * 0.32), Vector2(s * 0.78, s * 0.36)), col)
	# Inner white upward sync arrow
	var arrow_col := Color.WHITE if _fg_normal.is_equal_approx(col) else Color(0.14, 0.16, 0.19)
	var a_bot := c + Vector2(0.0, s * 0.18)
	var a_top := c + Vector2(0.0, -s * 0.18)
	draw_line(a_bot, a_top, arrow_col, 4.8 * sw, true)
	draw_line(a_top, a_top + Vector2(-s * 0.19, s * 0.17), arrow_col, 4.8 * sw, true)
	draw_line(a_top, a_top + Vector2(s * 0.19, s * 0.17), arrow_col, 4.8 * sw, true)
