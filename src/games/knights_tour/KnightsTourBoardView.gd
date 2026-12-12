@warning_ignore("integer_division")
class_name KnightsTourBoardView
extends Control

## 3D irregular-cutout Knight's Tour board inside a transparent SubViewport with
## PieceNode L-jump arc hops, step-numbered visited trail pads, legal jump dots, and trail rewind.

signal square_tapped(sq: int)

const TILE_HEIGHT: float = 0.24
const TILE_TOP_Y: float = TILE_HEIGHT * 0.5

var board: KnightsTourBoard = null
var input_enabled: bool = true

var _viewport_container: SubViewportContainer
var _viewport_mat: ShaderMaterial
var _grey_tween: Tween
var _viewport: SubViewport
var _world_root: Node3D
var _camera: Camera3D
var _tiles_root: Node3D
var _trail_root: Node3D
var _dots_root: Node3D
var _hint_root: Node3D
var _pieces_root: Node3D

var _tile_mesh: BoxMesh
var _mat_light_tile: ShaderMaterial
var _mat_dark_tile: ShaderMaterial
var _tex_disc: Texture2D
var _tex_piece_shadow: Texture2D
var _tex_ring: Texture2D
var _tex_soft_shadow: Texture2D
var _tex_square_glow: Texture2D
var _step_font: Font

var _tile_nodes: Dictionary = {} # sq -> MeshInstance3D
var _knight_node: PieceNode = null

var _cam_base_pos: Vector3 = Vector3.ZERO
var _shake_time_left: float = 0.0
var _shake_duration: float = 0.0
var _shake_strength: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	if ResourceLoader.exists("res://assets/fonts/Outfit-Black.ttf"):
		_step_font = load("res://assets/fonts/Outfit-Black.ttf")
	_create_procedural_textures()
	_create_tile_resources()
	_setup_3d_viewport()
	resized.connect(_update_camera_framing)
	call_deferred("_update_camera_framing")


func _process(delta: float) -> void:
	if _shake_time_left > 0.0 and _camera != null:
		_shake_time_left = maxf(0.0, _shake_time_left - delta)
		var t: float = _shake_time_left / maxf(0.001, _shake_duration)
		var amp: float = _shake_strength * t
		_camera.position = _cam_base_pos + Vector3(randf_range(-amp, amp), randf_range(-amp * 0.6, amp * 0.6), 0.0)
		if _shake_time_left <= 0.0:
			_camera.position = _cam_base_pos


func _create_procedural_textures() -> void:
	var sz: int = 128
	var c := float(sz - 1) * 0.5
	var img_disc := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var img_psh := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var img_ring := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var img_sh := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var img_sq := Image.create(sz, sz, false, Image.FORMAT_RGBA8)

	for y in range(sz):
		for x in range(sz):
			var dx: float = (float(x) - c) / c
			var dy: float = (float(y) - c) / c
			var r: float = sqrt(dx * dx + dy * dy)
			img_disc.set_pixel(x, y, Color(1, 1, 1, clampf((0.92 - r) * 14.0, 0.0, 1.0)))
			img_psh.set_pixel(x, y, Color(1, 1, 1, 1.0 - BoardView.smoothstep_f(0.32, 0.98, r)))
			img_ring.set_pixel(x, y, Color(1, 1, 1, clampf((0.12 - absf(r - 0.78)) * 18.0, 0.0, 1.0)))
			var s_r: float = maxf(absf(dx), absf(dy)) * 0.5 + r * 0.5
			img_sh.set_pixel(x, y, Color(0, 0, 0, clampf(1.0 - BoardView.smoothstep_f(0.45, 0.98, s_r), 0.0, 1.0) * 0.42))
			var box_d: float = maxf(absf(dx), absf(dy))
			var a_sq: float = 0.88 if box_d > 0.78 and box_d <= 0.98 else 0.34
			if box_d > 0.98:
				a_sq = 0.0
			img_sq.set_pixel(x, y, Color(1, 1, 1, a_sq))

	_tex_disc = ImageTexture.create_from_image(img_disc)
	_tex_piece_shadow = ImageTexture.create_from_image(img_psh)
	_tex_ring = ImageTexture.create_from_image(img_ring)
	_tex_soft_shadow = ImageTexture.create_from_image(img_sh)
	_tex_square_glow = ImageTexture.create_from_image(img_sq)


func _create_tile_resources() -> void:
	_tile_mesh = BoxMesh.new()
	_tile_mesh.size = Vector3(1.0, TILE_HEIGHT, 1.0)

	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode cull_back;

uniform vec4 top_color : source_color = vec4(0.95, 0.89, 0.72, 1.0);
uniform vec4 side_color : source_color = vec4(0.68, 0.56, 0.36, 1.0);
uniform float half_height = 0.12;
varying vec3 v_local_normal;
varying float v_local_y;

void vertex() {
	v_local_normal = NORMAL;
	v_local_y = VERTEX.y;
}

void fragment() {
	if (v_local_normal.y > 0.5) {
		vec2 d = abs(UV - vec2(0.5)) * 2.0;
		float edge = max(d.x, d.y);
		float center_glow = 1.0 + 0.05 * (1.0 - length(UV - vec2(0.5)));
		float bevel = mix(1.0, 0.87, smoothstep(0.93, 1.0, edge));
		ALBEDO = top_color.rgb * center_glow * bevel;
		ROUGHNESS = 0.45;
		SPECULAR = 0.30;
	} else {
		float t = clamp((v_local_y + half_height) / max(0.001, half_height * 2.0), 0.0, 1.0);
		float shade = mix(0.68, 1.04, t);
		ALBEDO = side_color.rgb * shade;
		ROUGHNESS = 0.58;
		SPECULAR = 0.18;
	}
}
"""
	_mat_light_tile = ShaderMaterial.new()
	_mat_light_tile.shader = sh
	_mat_light_tile.set_shader_parameter("top_color", Color("f4e4bc"))
	_mat_light_tile.set_shader_parameter("side_color", Color("b59b67"))

	_mat_dark_tile = ShaderMaterial.new()
	_mat_dark_tile.shader = sh
	_mat_dark_tile.set_shader_parameter("top_color", Color("cca96c"))
	_mat_dark_tile.set_shader_parameter("side_color", Color("8b6e3f"))


func _setup_3d_viewport() -> void:
	_viewport_container = SubViewportContainer.new()
	_viewport_container.set_anchors_preset(Control.PRESET_FULL_RECT)
	_viewport_container.stretch = true
	_viewport_container.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var vp_shader := Shader.new()
	vp_shader.code = """
shader_type canvas_item;
uniform float desaturate : hint_range(0.0, 1.0) = 0.0;
void fragment() {
	vec4 tex = texture(TEXTURE, UV);
	float lum = dot(tex.rgb, vec3(0.299, 0.587, 0.114));
	vec3 gray = vec3(lum * 0.84);
	COLOR = vec4(mix(tex.rgb, gray, desaturate), tex.a);
}
"""
	_viewport_mat = ShaderMaterial.new()
	_viewport_mat.shader = vp_shader
	_viewport_mat.set_shader_parameter("desaturate", 0.0)
	_viewport_container.material = _viewport_mat
	add_child(_viewport_container)

	_viewport = SubViewport.new()
	_viewport.transparent_bg = true
	_viewport.own_world_3d = true
	_viewport.msaa_3d = Viewport.MSAA_DISABLED if OS.has_feature("mobile") else Viewport.MSAA_4X
	_viewport_container.add_child(_viewport)

	_world_root = Node3D.new()
	_viewport.add_child(_world_root)

	var world_env := WorldEnvironment.new()
	var env := Environment.new()
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.92, 0.92, 0.90)
	env.ambient_light_energy = 0.72
	world_env.environment = env
	_world_root.add_child(world_env)

	var dir_light := DirectionalLight3D.new()
	dir_light.light_energy = 0.62
	dir_light.rotation_degrees = Vector3(-58.0, -25.0, 0.0)
	_world_root.add_child(dir_light)

	_camera = Camera3D.new()
	_camera.projection = Camera3D.PROJECTION_PERSPECTIVE
	_camera.fov = 21.0
	_camera.near = 0.5
	_camera.far = 120.0
	_world_root.add_child(_camera)

	_tiles_root = Node3D.new()
	_world_root.add_child(_tiles_root)

	_trail_root = Node3D.new()
	_world_root.add_child(_trail_root)

	_dots_root = Node3D.new()
	_world_root.add_child(_dots_root)

	_hint_root = Node3D.new()
	_world_root.add_child(_hint_root)

	_pieces_root = Node3D.new()
	_world_root.add_child(_pieces_root)


func set_board(new_board: KnightsTourBoard, animate_intro: bool = false) -> void:
	board = new_board
	clear_hint()
	_rebuild_tiles(animate_intro)
	_update_camera_framing()
	_rebuild_knight(animate_intro)
	sync_trail_and_dots()


func move_knight_to(sq: int) -> void:
	if board == null or _knight_node == null or not is_instance_valid(_knight_node):
		return
	var cam_basis: Basis = _camera.global_transform.basis if _camera != null and _camera.is_inside_tree() else Basis.IDENTITY
	_knight_node.square = sq
	_knight_node.set_row_priority(sq / board.width)
	_knight_node.move_to_world(_tile_top_center(sq), 0.21, 0.28, cam_basis, false)
	_pulse_tile_impact(sq, 0.16)
	sync_trail_and_dots()


func sync_trail_and_dots() -> void:
	for c in _trail_root.get_children():
		c.queue_free()
	for c in _dots_root.get_children():
		c.queue_free()
	if board == null:
		return

	var cur_sq: int = board.current_square()
	# 1. Visited trail pads + step order numbers
	for idx in range(board.path.size()):
		var sq: int = board.path[idx]
		var is_cur: bool = (sq == cur_sq)
		var pad_col := Color("ffe074") if is_cur else Color(0.32, 0.85, 0.56, 0.65)
		_add_marker(_trail_root, sq, _tex_square_glow, pad_col, 0.94, 1)

		if not is_cur:
			var num_lbl := Label3D.new()
			num_lbl.text = str(idx + 1)
			num_lbl.font_size = 64
			num_lbl.outline_size = 10
			num_lbl.pixel_size = 0.0056
			num_lbl.modulate = Color("0f172a")
			num_lbl.outline_modulate = Color(1.0, 1.0, 1.0, 0.82)
			if _step_font != null:
				num_lbl.font = _step_font
			num_lbl.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
			num_lbl.position = _tile_top_center(sq) + Vector3(0.0, 0.012, 0.0)
			num_lbl.render_priority = 4
			_trail_root.add_child(num_lbl)

	# 2. Bright unvisited legal L-jump target dots
	var legals := board.get_legal_next_squares()
	for nsq in legals:
		_add_marker(_dots_root, nsq, _tex_disc, Color(0.98, 0.99, 1.0, 0.88), 0.30, 5)
		_add_marker(_dots_root, nsq, _tex_ring, Color(0.14, 0.42, 0.28, 0.45), 0.44, 4)


func show_hint(hint_data: Dictionary, stage: int) -> void:
	clear_hint()
	if board == null or hint_data.is_empty():
		return
	var next_sq: int = int(hint_data.get("next_sq", -1))
	var preview: Array = hint_data.get("preview", [])
	if next_sq < 0:
		return

	_add_marker(_hint_root, next_sq, _tex_square_glow, Color("38bdf8"), 0.96, 6)
	if stage >= 2 and preview.size() > 1:
		for i in range(1, preview.size()):
			var psq: int = int(preview[i])
			_add_marker(_hint_root, psq, _tex_ring, Color("ffe074"), 0.72, 7)


func clear_hint() -> void:
	for c in _hint_root.get_children():
		c.queue_free()


func play_victory_wave() -> void:
	input_enabled = false
	clear_hint()
	shake_camera(0.032, 0.22)
	if board == null:
		return
	for i in range(board.path.size()):
		var sq: int = board.path[i]
		_spawn_burst(_tile_top_center(sq) + Vector3(0.0, 0.03, 0.0), Color("ffe074"), float(i) * 0.022)


func set_greyscale(enabled: bool) -> void:
	if _viewport_mat == null:
		return
	if _grey_tween and _grey_tween.is_valid():
		_grey_tween.kill()
	var target: float = 0.88 if enabled else 0.0
	var current: float = float(_viewport_mat.get_shader_parameter("desaturate"))
	_grey_tween = create_tween()
	_grey_tween.tween_method(
		func(v: float): _viewport_mat.set_shader_parameter("desaturate", v),
		current,
		target,
		0.26
	)


func shake_camera(strength: float, duration: float) -> void:
	_shake_strength = strength
	_shake_duration = duration
	_shake_time_left = duration


func _update_camera_framing() -> void:
	if _camera == null or not _camera.is_inside_tree():
		return
	var w: int = board.width if board != null else 5
	var h: int = board.height if board != null else 5
	var view_w: float = maxf(100.0, size.x)
	var view_h: float = maxf(100.0, size.y)
	var aspect: float = view_w / view_h

	var center := Vector3(float(w - 1) * 0.5, 0.0, float(h - 1) * 0.5)
	var half_fov: float = deg_to_rad(_camera.fov * 0.5)
	var span_x: float = float(w) + 0.72
	var span_z: float = float(h) + 1.15
	var dist_w: float = (span_x * 0.5) / (tan(half_fov) * aspect)
	var dist_h: float = (span_z * 0.5 * 0.90) / tan(half_fov)
	var dist: float = maxf(dist_w, dist_h)

	var pitch_rad: float = deg_to_rad(65.0)
	_cam_base_pos = center + Vector3(0.0, dist * sin(pitch_rad), dist * cos(pitch_rad))
	_camera.position = _cam_base_pos
	_camera.look_at(center + Vector3(0.0, -0.04, 0.08), Vector3.UP)


func _rebuild_tiles(animate_intro: bool) -> void:
	_tile_nodes.clear()
	for c in _tiles_root.get_children():
		c.queue_free()
	if board == null:
		return

	var shadow_mesh := QuadMesh.new()
	shadow_mesh.size = Vector2(1.34, 1.34)
	var shadow_mat := StandardMaterial3D.new()
	shadow_mat.albedo_texture = _tex_soft_shadow
	shadow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shadow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	shadow_mat.render_priority = 0

	for y in range(board.height):
		for x in range(board.width):
			var sq: int = y * board.width + x
			if not board.is_valid_square(sq):
				continue
			var tile := MeshInstance3D.new()
			tile.mesh = _tile_mesh
			tile.material_override = _mat_light_tile if ((x + y) % 2 == 0) else _mat_dark_tile
			tile.position = Vector3(float(x), 0.0, float(y))
			_tiles_root.add_child(tile)
			_tile_nodes[sq] = tile

			var sh := MeshInstance3D.new()
			sh.mesh = shadow_mesh
			sh.material_override = shadow_mat
			sh.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
			sh.position = Vector3(float(x) + 0.03, -TILE_HEIGHT * 0.5 - 0.015, float(y) + 0.16)
			_tiles_root.add_child(sh)

			if animate_intro:
				var delay: float = float(x + y) * 0.018
				tile.position.y = 0.26
				tile.scale = Vector3(0.86, 0.86, 0.86)
				sh.scale = Vector3(0.75, 0.75, 0.75)
				var tw := tile.create_tween().set_parallel(true)
				tw.tween_property(tile, "position:y", 0.0, 0.20).set_delay(delay).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
				tw.tween_property(tile, "scale", Vector3.ONE, 0.18).set_delay(delay).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
				tw.tween_property(sh, "scale", Vector3.ONE, 0.20).set_delay(delay)


func _rebuild_knight(animate_intro: bool) -> void:
	if _knight_node != null and is_instance_valid(_knight_node):
		_knight_node.queue_free()
	_knight_node = null
	if board == null:
		return

	var sq: int = board.current_square()
	_knight_node = PieceNode.new()
	_pieces_root.add_child(_knight_node)
	_knight_node.set_shadow_texture(_tex_piece_shadow)
	_knight_node.setup(ChessConstants.B_KNIGHT, sq, sq / board.width)
	_knight_node.position = _tile_top_center(sq)
	if animate_intro:
		_knight_node.play_spawn_pop(0.12)


func _add_marker(parent_n: Node3D, sq: int, tex: Texture2D, col: Color, quad_sz: float, prio: int) -> void:
	var mi := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(quad_sz, quad_sz)
	mi.mesh = q
	mi.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	mi.position = _tile_top_center(sq) + Vector3(0.0, 0.005 + float(prio) * 0.001, 0.0)
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.albedo_color = col
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.render_priority = prio
	mi.material_override = mat
	parent_n.add_child(mi)


func _pulse_tile_impact(sq: int, delay: float) -> void:
	if not _tile_nodes.has(sq):
		return
	var tile: MeshInstance3D = _tile_nodes[sq]
	if not is_instance_valid(tile):
		return
	var tw := tile.create_tween()
	tw.tween_interval(delay)
	tw.tween_property(tile, "position:y", -0.04, 0.05)
	tw.tween_property(tile, "position:y", 0.0, 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _spawn_burst(center: Vector3, col: Color, delay: float) -> void:
	var ring_mi := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(1.0, 1.0)
	ring_mi.mesh = q
	ring_mi.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	ring_mi.position = center
	ring_mi.scale = Vector3(0.30, 0.30, 1.0)
	ring_mi.visible = false
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = _tex_ring
	mat.albedo_color = col
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.render_priority = 45
	ring_mi.material_override = mat
	_hint_root.add_child(ring_mi)

	var tw := ring_mi.create_tween()
	tw.tween_interval(delay)
	tw.tween_callback(func(): ring_mi.visible = true)
	tw.tween_property(ring_mi, "scale", Vector3(1.4, 1.4, 1.0), 0.28).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(mat, "albedo_color:a", 0.0, 0.28)
	tw.tween_callback(ring_mi.queue_free)


func _tile_top_center(sq: int) -> Vector3:
	var w: int = board.width if board != null else 5
	return Vector3(float(sq % w), TILE_TOP_Y, float(sq / w))


func _screen_to_square(local_pos: Vector2) -> int:
	if board == null or _camera == null or _viewport == null or size.x <= 1.0 or size.y <= 1.0:
		return -1
	var vp_pt := Vector2(
		local_pos.x / size.x * float(_viewport.size.x),
		local_pos.y / size.y * float(_viewport.size.y)
	)
	var ray_o := _camera.project_ray_origin(vp_pt)
	var ray_d := _camera.project_ray_normal(vp_pt)
	if absf(ray_d.y) < 0.0001:
		return -1
	var t := (TILE_TOP_Y - ray_o.y) / ray_d.y
	if t <= 0.0:
		return -1
	var pt := ray_o + ray_d * t
	var x := roundi(pt.x)
	var y := roundi(pt.z)
	if x < 0 or x >= board.width or y < 0 or y >= board.height:
		return -1
	var sq := y * board.width + x
	return sq if board.is_valid_square(sq) else -1


func _gui_input(event: InputEvent) -> void:
	if not input_enabled or board == null:
		return
	var tapped_pos := Vector2(-1, -1)
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			tapped_pos = mb.position
	elif event is InputEventScreenTouch:
		var st: InputEventScreenTouch = event
		if st.pressed:
			tapped_pos = st.position
	if tapped_pos.x >= 0.0:
		var sq := _screen_to_square(tapped_pos)
		if sq != -1:
			square_tapped.emit(sq)
