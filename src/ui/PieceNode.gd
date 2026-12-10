class_name PieceNode
extends Node3D

## 3D chess piece holder: renders the glossy 2.5D piece sprite cleanly above the 3D tile
## with arc-hop movement, landing squash/stretch, selection pop, check shudder, and defeat VFX.

var square: int = -1
var piece_code: int = ChessConstants.EMPTY

var _pivot: Node3D
var _sprite: Sprite3D
var _shadow: MeshInstance3D
var _shadow_mat: StandardMaterial3D
var _tween: Tween
var _fx_tween: Tween
var _rest_render_priority: int = 4


func _init() -> void:
	_shadow = MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(0.88, 0.64)
	_shadow.mesh = quad
	_shadow.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	_shadow.position = Vector3(0.04, 0.004, 0.14)
	add_child(_shadow)

	_pivot = Node3D.new()
	_pivot.position = Vector3(0.0, 0.022, 0.26)
	add_child(_pivot)

	_sprite = Sprite3D.new()
	_sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_sprite.transparent = true
	_sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_sprite.pixel_size = 0.0046
	# Canvas is 200x281 with piece bottom outline at ~y=273 (132.5px below center 140.5).
	# offset.y = 134.0 + slight Y elevation prevents bottom clipping while z=0.26 centers the base in the tile.
	_sprite.offset = Vector2(0.0, 134.0)
	_pivot.add_child(_sprite)


func set_shadow_texture(tex: Texture2D) -> void:
	_shadow_mat = StandardMaterial3D.new()
	_shadow_mat.albedo_texture = tex
	_shadow_mat.albedo_color = Color(0.0, 0.0, 0.0, 0.34)
	_shadow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_shadow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_shadow_mat.render_priority = 3
	_shadow.material_override = _shadow_mat


func setup(p_code: int, sq: int, row_y: int) -> void:
	piece_code = p_code
	square = sq
	var tex_path: String = ChessConstants.piece_texture_path(p_code)
	if tex_path != "" and ResourceLoader.exists(tex_path):
		_sprite.texture = load(tex_path)
	_rest_render_priority = 4 + row_y * 2
	_sprite.render_priority = _rest_render_priority


func set_row_priority(row_y: int) -> void:
	_rest_render_priority = 4 + row_y * 2
	_sprite.render_priority = _rest_render_priority


func _reset_tweens() -> void:
	if _tween and _tween.is_valid():
		_tween.kill()
	if _fx_tween and _fx_tween.is_valid():
		_fx_tween.kill()
	_restore_rest_pose()


func _restore_rest_pose() -> void:
	_pivot.basis = Basis.IDENTITY
	_pivot.position = Vector3(0.0, 0.022, 0.26)
	_sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_sprite.rotation = Vector3.ZERO
	_sprite.scale = Vector3.ONE
	_sprite.render_priority = _rest_render_priority
	_shadow.position = Vector3(0.04, 0.004, 0.14)
	_shadow.scale = Vector3.ONE
	if _shadow_mat != null:
		_shadow_mat.albedo_color.a = 0.34


func play_spawn_pop(delay: float) -> void:
	_reset_tweens()
	_pivot.position = Vector3(0.0, 0.34, 0.26)
	_sprite.scale = Vector3(0.72, 0.72, 1.0)
	_sprite.modulate = Color(1.0, 1.0, 1.0, 0.0)
	if _shadow_mat != null:
		_shadow_mat.albedo_color.a = 0.0

	_fx_tween = create_tween().set_parallel(true)
	_fx_tween.tween_property(_pivot, "position:y", 0.022, 0.24).set_delay(delay).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_fx_tween.tween_property(_sprite, "scale", Vector3.ONE, 0.22).set_delay(delay).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_fx_tween.tween_property(_sprite, "modulate:a", 1.0, 0.16).set_delay(delay)
	if _shadow_mat != null:
		_fx_tween.tween_property(_shadow_mat, "albedo_color:a", 0.34, 0.18).set_delay(delay)


func set_selected(selected: bool) -> void:
	if _fx_tween and _fx_tween.is_valid():
		_fx_tween.kill()
	_fx_tween = create_tween().set_parallel(true)
	if selected:
		_fx_tween.tween_property(_pivot, "position:y", 0.075, 0.11).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		_fx_tween.tween_property(_sprite, "scale", Vector3(1.07, 1.07, 1.0), 0.11).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		_fx_tween.tween_property(_shadow, "scale", Vector3(0.92, 0.92, 0.92), 0.11)
	else:
		_fx_tween.tween_property(_pivot, "position:y", 0.022, 0.10).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		_fx_tween.tween_property(_sprite, "scale", Vector3.ONE, 0.10)
		_fx_tween.tween_property(_shadow, "scale", Vector3.ONE, 0.10)


func move_to_world(
	target_pos: Vector3,
	duration: float = 0.25,
	arc_height: float = 0.22,
	cam_basis: Basis = Basis.IDENTITY,
	is_capture: bool = false
) -> void:
	var start_pos: Vector3 = position
	_reset_tweens()
	_sprite.modulate = Color.WHITE

	if duration <= 0.0:
		position = target_pos
		return

	var use_3d_tilt: bool = cam_basis != Basis.IDENTITY
	if use_3d_tilt:
		_pivot.basis = cam_basis
		_sprite.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	_sprite.render_priority = 42

	var delta: Vector3 = target_pos - start_pos
	var xz_dist: float = Vector2(delta.x, delta.z).length()
	var dir_x: float = (delta.x / xz_dist) if xz_dist > 0.001 else 0.0
	var dir_z: float = (delta.z / xz_dist) if xz_dist > 0.001 else 0.0
	var swell_amp: float = 0.11 if is_capture else 0.08

	_tween = create_tween()
	_tween.tween_method(
		func(t: float) -> void:
			var slide_t: float = 1.0 - pow(1.0 - t, 2.4)
			var arc: float = sin(t * PI)
			position = start_pos.lerp(target_pos, slide_t)
			_pivot.position.y = 0.022 + arc * arc_height
			var s: float = 1.0 + arc * swell_amp
			_sprite.scale = Vector3(s, s, 1.0)
			if use_3d_tilt:
				var pitch_deg: float = clampf(dir_z * 15.0 - 4.0, -18.0, 18.0) * arc
				var roll_deg: float = -dir_x * 13.0 * arc
				var yaw_deg: float = dir_x * 9.0 * arc
				_sprite.rotation_degrees = Vector3(pitch_deg, yaw_deg, roll_deg)
			_shadow.position = Vector3(0.04 + 0.09 * arc, 0.004, 0.14 + 0.12 * arc)
			var sh_s: float = 1.0 - 0.30 * arc
			_shadow.scale = Vector3(sh_s, sh_s, sh_s)
			if _shadow_mat != null:
				_shadow_mat.albedo_color.a = 0.34 * (1.0 - 0.44 * arc),
		0.0,
		1.0,
		duration
	)
	_tween.tween_callback(_on_move_landed)


func _on_move_landed() -> void:
	_restore_rest_pose()
	if _fx_tween and _fx_tween.is_valid():
		_fx_tween.kill()
	_fx_tween = create_tween()
	_fx_tween.tween_property(_sprite, "scale", Vector3(1.13, 0.87, 1.0), 0.052).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_fx_tween.tween_property(_sprite, "scale", Vector3.ONE, 0.115).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func play_check_shudder() -> void:
	if _fx_tween and _fx_tween.is_valid():
		_fx_tween.kill()
	_fx_tween = create_tween()
	_fx_tween.tween_property(_sprite, "modulate", Color(1.0, 0.45, 0.45, 1.0), 0.05)
	_fx_tween.parallel().tween_property(_pivot, "position:x", 0.075, 0.045)
	_fx_tween.tween_property(_pivot, "position:x", -0.075, 0.055)
	_fx_tween.tween_property(_pivot, "position:x", 0.045, 0.045)
	_fx_tween.tween_property(_pivot, "position:x", 0.0, 0.045)
	_fx_tween.parallel().tween_property(_sprite, "modulate", Color.WHITE, 0.10)


func play_captured_pop() -> void:
	_reset_tweens()
	_sprite.render_priority = 3
	_fx_tween = create_tween().set_parallel(true)
	_fx_tween.tween_property(_sprite, "scale", Vector3(0.25, 0.25, 1.0), 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	_fx_tween.tween_property(_sprite, "modulate:a", 0.0, 0.13)
	_fx_tween.tween_property(_pivot, "position:y", 0.14, 0.14)
	if _shadow_mat != null:
		_fx_tween.tween_property(_shadow_mat, "albedo_color:a", 0.0, 0.12)
	_fx_tween.chain().tween_callback(queue_free)


func play_defeat_animation(cam_basis: Basis) -> void:
	_reset_tweens()

	# Freeze billboard to current camera orientation so we can topple the King sideways in screen space
	if _pivot.is_inside_tree():
		_pivot.global_transform = Transform3D(cam_basis, _pivot.global_position)
	_sprite.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	_sprite.render_priority = 55

	_tween = create_tween()
	# 1. Hit recoil & crimson flash
	_tween.set_parallel(true)
	_tween.tween_property(_sprite, "modulate", Color(1.0, 0.28, 0.28, 1.0), 0.10)
	_tween.tween_property(_pivot, "position:y", 0.16, 0.10).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_tween.tween_property(_sprite, "scale", Vector3(1.12, 0.90, 1.0), 0.10)

	# 2. Topple sideways onto the tile
	_tween.chain().set_parallel(true)
	_tween.tween_property(_sprite, "rotation_degrees:z", 86.0, 0.42).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	_tween.tween_property(_pivot, "position", Vector3(-0.18, 0.05, 0.26), 0.36).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	_tween.tween_property(_sprite, "scale", Vector3(0.96, 0.96, 1.0), 0.22)
	if _shadow_mat != null:
		_tween.tween_property(_shadow_mat, "albedo_color:a", 0.0, 0.45)

	# 3. Fade away cleanly after falling
	_tween.chain().set_parallel(true)
	_tween.tween_property(_sprite, "modulate", Color(0.75, 0.20, 0.20, 0.0), 0.28).set_delay(0.10)
