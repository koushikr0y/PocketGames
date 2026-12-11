extends CanvasLayer

## Autoload scene transition manager driven by res://transition.gdshader.
## Provides cohesive chessboard-wave and iris wipes seamlessly across scene changes.

enum Style { CHESS_GRID, HEX_IRIS }

const TRANSITION_SHADER_PATH := "res://transition.gdshader"

var _overlay: ColorRect
var _mat: ShaderMaterial
var _is_busy: bool = false


func _ready() -> void:
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS

	_overlay = ColorRect.new()
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.color = Color("111822")
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.visible = false
	add_child(_overlay)

	if ResourceLoader.exists(TRANSITION_SHADER_PATH):
		var sh: Shader = load(TRANSITION_SHADER_PATH)
		_mat = ShaderMaterial.new()
		_mat.shader = sh
		_mat.set_shader_parameter("use_sprite_alpha", true)
		_mat.set_shader_parameter("use_transition_texture", false)
		_mat.set_shader_parameter("position", Vector2(0.5, 0.5))
		_overlay.material = _mat


func is_transitioning() -> bool:
	return _is_busy


func change_scene(
	scene_path: String,
	style: Style = Style.CHESS_GRID,
	curtain_color: Color = Color("111822"),
	close_duration: float = 0.28,
	open_duration: float = 0.34
) -> void:
	if _is_busy:
		return
	_is_busy = true
	_overlay.color = curtain_color
	_overlay.visible = true
	_overlay.mouse_filter = Control.MOUSE_FILTER_STOP

	if _mat == null:
		get_tree().change_scene_to_file(scene_path)
		_finish_immediately()
		return

	if close_duration > 0.0:
		_configure_style(style, true)
		var start_p: float = -0.16
		var end_p: float = 1.68
		_mat.set_shader_parameter("progress", start_p)

		var tw_close := create_tween()
		tw_close.tween_method(
			func(v: float): _mat.set_shader_parameter("progress", v),
			start_p,
			end_p,
			close_duration
		).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
		await tw_close.finished
	else:
		_configure_style(style, false)
		_mat.set_shader_parameter("progress", -0.16)

	get_tree().change_scene_to_file(scene_path)
	# Let the new scene run _ready() and first layout pass cleanly behind the curtain
	await get_tree().process_frame
	await get_tree().process_frame

	_configure_style(style, false)
	var open_start: float = -0.16
	var open_end: float = 1.68
	_mat.set_shader_parameter("progress", open_start)

	var tw_open := create_tween()
	tw_open.tween_method(
		func(v: float): _mat.set_shader_parameter("progress", v),
		open_start,
		open_end,
		open_duration
	).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	await tw_open.finished

	_finish_immediately()


func _configure_style(style: Style, closing: bool) -> void:
	if _mat == null:
		return
	_mat.set_shader_parameter("invert", closing)
	_mat.set_shader_parameter("position", Vector2(0.5, 0.5))
	match style:
		Style.CHESS_GRID:
			_mat.set_shader_parameter("transition_type", 0)
			_mat.set_shader_parameter("grid_size", Vector2(5.0, 9.0))
			_mat.set_shader_parameter("rotation_angle", 0.0)
			_mat.set_shader_parameter("basic_feather", 0.04)
			_mat.set_shader_parameter("progress_bias", Vector2(0.40, 0.35))
		Style.HEX_IRIS:
			_mat.set_shader_parameter("transition_type", 2)
			_mat.set_shader_parameter("edges", 6)
			_mat.set_shader_parameter("grid_size", Vector2(1.0, 1.0))
			_mat.set_shader_parameter("rotation_angle", 15.0)
			_mat.set_shader_parameter("shape_feather", 0.14)
			_mat.set_shader_parameter("progress_bias", Vector2.ZERO)


func _finish_immediately() -> void:
	_overlay.visible = false
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_is_busy = false
