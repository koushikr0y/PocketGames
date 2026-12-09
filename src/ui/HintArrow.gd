class_name HintArrow
extends Control

## Draws an animated glowing hint arrow and ring highlights between two squares.

var active: bool = false
var from_pos: Vector2 = Vector2.ZERO
var to_pos: Vector2 = Vector2.ZERO
var tile_size: float = 100.0
var _pulse_time: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func show_hint(p_from: Vector2, p_to: Vector2, p_tile_size: float) -> void:
	from_pos = p_from
	to_pos = p_to
	tile_size = p_tile_size
	active = true
	_pulse_time = 0.0
	visible = true
	queue_redraw()


func clear_hint() -> void:
	active = false
	visible = false
	queue_redraw()


func _process(delta: float) -> void:
	if not active:
		return
	_pulse_time += delta * 4.0
	queue_redraw()


func _draw() -> void:
	if not active:
		return
	var alpha: float = 0.72 + 0.25 * sin(_pulse_time)
	var col := Color(1.0, 0.88, 0.25, alpha)
	var border_col := Color(0.25, 0.16, 0.02, alpha * 0.85)

	# Rings on origin & target
	var r: float = tile_size * 0.36
	draw_arc(from_pos, r, 0.0, TAU, 36, col, maxf(4.0, tile_size * 0.055), true)
	draw_arc(to_pos, r * 1.05, 0.0, TAU, 36, col, maxf(4.0, tile_size * 0.06), true)

	# Arrow shaft & head
	var dir := (to_pos - from_pos)
	var dist := dir.length()
	if dist < 4.0:
		return
	var u := dir / dist
	var perp := Vector2(-u.y, u.x)
	var start_pt := from_pos + u * (tile_size * 0.15)
	var head_len := minf(dist * 0.42, tile_size * 0.34)
	var shaft_end := to_pos - u * head_len
	var half_w := maxf(5.0, tile_size * 0.075)
	var head_w := half_w * 2.2

	# Outline behind shaft + head
	draw_line(start_pt, shaft_end, border_col, half_w * 2.0 + 4.0, true)
	draw_line(start_pt, shaft_end, col, half_w * 2.0, true)

	var tip := to_pos - u * (tile_size * 0.06)
	var left_pt := shaft_end + perp * head_w
	var right_pt := shaft_end - perp * head_w
	draw_colored_polygon(PackedVector2Array([tip, left_pt, right_pt]), col)
