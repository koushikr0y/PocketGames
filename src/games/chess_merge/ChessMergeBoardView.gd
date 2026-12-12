@warning_ignore("integer_division")
class_name ChessMergeBoardView
extends Control

## 3D 4x4 Chess Merge board inside a transparent SubViewport, supporting touch/mouse
## swipes, desktop arrow/WASD keys, 3D piece glides, rank glow pads, and merge VFX.

signal swipe_requested(dir: Vector2i)

const TILE_HEIGHT: float = 0.24
const TILE_TOP_Y: float = TILE_HEIGHT * 0.5
const SWIPE_THRESHOLD_PX: float = 38.0

var board: ChessMergeBoard = null
var input_enabled: bool = true

var _viewport_container: SubViewportContainer
var _viewport_mat: ShaderMaterial
var _grey_tween: Tween
var _viewport: SubViewport
var _world_root: Node3D
var _camera: Camera3D
var _tiles_root: Node3D
var _overlays_root: Node3D
var _pieces_root: Node3D

var _tile_mesh: BoxMesh
var _mat_light_tile: ShaderMaterial
var _mat_dark_tile: ShaderMaterial
var _tex_disc: Texture2D
var _tex_piece_shadow: Texture2D
var _tex_ring: Texture2D
var _tex_soft_shadow: Texture2D
var _tex_square_glow: Texture2D

var _piece_nodes: Dictionary = {} # sq -> PieceNode
var _tile_nodes: Dictionary = {}  # sq -> MeshInstance3D

var _drag_active: bool = false
var _drag_start: Vector2 = Vector2.ZERO
var _cam_base_pos: Vector3 = Vector3.ZERO
var _shake_time_left: float = 0.0
var _shake_duration: float = 0.0
var _shake_strength: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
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
			var a_sq: float = 0.88 if box_d > 0.80 and box_d <= 0.98 else 0.24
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
	_camera.fov = 20.0
	_camera.near = 0.5
	_camera.far = 100.0
	_world_root.add_child(_camera)

	_tiles_root = Node3D.new()
	_world_root.add_child(_tiles_root)

	_overlays_root = Node3D.new()
	_world_root.add_child(_overlays_root)

	_pieces_root = Node3D.new()
	_world_root.add_child(_pieces_root)


func set_board(new_board: ChessMergeBoard, animate_intro: bool = false) -> void:
	board = new_board
	if _tile_nodes.is_empty():
		_rebuild_tiles(animate_intro)
		_update_camera_framing()
	_rebuild_all_pieces(animate_intro)
	_rebuild_rank_pads()


func apply_slide_result(res: Dictionary, new_board: ChessMergeBoard) -> void:
	board = new_board
	var slides: Array = res.get("slides", [])
	var merges: Array = res.get("merges", [])
	var spawn: Dictionary = res.get("spawn", {})

	var cam_basis: Basis = _camera.global_transform.basis if _camera != null and _camera.is_inside_tree() else Basis.IDENTITY
	var next_nodes: Dictionary = {}
	var occupied_dests: Dictionary = {}
	var slide_dur: float = 0.14

	# Move static / non-sliding pieces directly into next_nodes
	var moved_from: Dictionary = {}
	for sl in slides:
		moved_from[int(sl.from_sq)] = true
	for sq_key in _piece_nodes.keys():
		var sq: int = int(sq_key)
		if not moved_from.has(sq):
			next_nodes[sq] = _piece_nodes[sq]

	for sl in slides:
		var from_sq: int = int(sl.from_sq)
		var to_sq: int = int(sl.to_sq)
		var consumed: bool = bool(sl.consumed)
		if not _piece_nodes.has(from_sq):
			continue
		var pnode: PieceNode = _piece_nodes[from_sq]
		pnode.square = to_sq
		pnode.set_row_priority(to_sq / 4)
		pnode.move_to_world(_tile_top_center(to_sq), slide_dur, 0.14, cam_basis, false)
		if consumed:
			var pop_tw := pnode.create_tween()
			pop_tw.tween_interval(slide_dur * 0.72)
			pop_tw.tween_callback(pnode.play_captured_pop)
		else:
			next_nodes[to_sq] = pnode
			occupied_dests[to_sq] = true

	_piece_nodes = next_nodes

	# Handle merges: upgrade surviving node, pulse tile, spawn radial burst
	for mg in merges:
		var m_sq: int = int(mg.sq)
		var new_tier: int = int(mg.new_tier)
		var glow_col: Color = ChessMergeBoard.tier_glow_color(new_tier)
		if _piece_nodes.has(m_sq):
			var surv: PieceNode = _piece_nodes[m_sq]
			var up_tw := surv.create_tween()
			up_tw.tween_interval(slide_dur * 0.85)
			up_tw.tween_callback(func():
				if is_instance_valid(surv):
					surv.setup(ChessMergeBoard.tier_piece_code(new_tier), m_sq, m_sq / 4)
					surv.play_spawn_pop(0.0)
			)
		_pulse_tile_impact(m_sq, slide_dur * 0.88)
		_spawn_merge_burst(m_sq, glow_col, slide_dur * 0.88)
		if new_tier >= 5:
			shake_camera(0.032, 0.15)

	# Spawn new tile
	if not spawn.is_empty():
		var sp_sq: int = int(spawn.sq)
		var sp_tier: int = int(spawn.tier)
		var node := _spawn_piece_node(sp_sq, sp_tier)
		node.play_spawn_pop(slide_dur * 0.78)
		_piece_nodes[sp_sq] = node

	_rebuild_rank_pads()


func apply_undo_result(old_board: ChessMergeBoard, last_res: Dictionary) -> void:
	board = old_board
	var cam_basis: Basis = _camera.global_transform.basis if _camera != null and _camera.is_inside_tree() else Basis.IDENTITY
	var undo_dur: float = 0.16

	# Remove newly spawned tile cleanly
	var spawn: Dictionary = last_res.get("spawn", {})
	if not spawn.is_empty():
		var sp_sq: int = int(spawn.sq)
		if _piece_nodes.has(sp_sq):
			var sp_node: PieceNode = _piece_nodes[sp_sq]
			_piece_nodes.erase(sp_sq)
			sp_node.play_captured_pop()

	# Reverse slides and split merges cleanly
	var slides: Array = last_res.get("slides", [])
	var reversed_nodes: Dictionary = {}
	var moved_to: Dictionary = {}
	for sl in slides:
		moved_to[int(sl.to_sq)] = true

	for sq_key in _piece_nodes.keys():
		var sq: int = int(sq_key)
		if not moved_to.has(sq):
			reversed_nodes[sq] = _piece_nodes[sq]

	for sl in slides:
		var from_sq: int = int(sl.from_sq)
		var to_sq: int = int(sl.to_sq)
		var tier: int = int(sl.tier)
		var consumed: bool = bool(sl.consumed)
		var pnode: PieceNode = null
		if not consumed and _piece_nodes.has(to_sq):
			pnode = _piece_nodes[to_sq]
			_piece_nodes.erase(to_sq)
		else:
			pnode = _spawn_piece_node(to_sq, tier)
			pnode.position = _tile_top_center(to_sq)
		pnode.square = from_sq
		pnode.set_row_priority(from_sq / 4)
		pnode.setup(ChessMergeBoard.tier_piece_code(tier), from_sq, from_sq / 4)
		pnode.move_to_world(_tile_top_center(from_sq), undo_dur, 0.14, cam_basis, false)
		reversed_nodes[from_sq] = pnode

	_piece_nodes = reversed_nodes
	# Safety reconciliation to guarantee visual pieces match board array 100%
	for sq in range(ChessMergeBoard.CELL_COUNT):
		var expected_tier: int = board.cells[sq]
		if expected_tier == 0 and _piece_nodes.has(sq):
			_piece_nodes[sq].queue_free()
			_piece_nodes.erase(sq)
		elif expected_tier > 0 and not _piece_nodes.has(sq):
			var fix_node := _spawn_piece_node(sq, expected_tier)
			fix_node.play_spawn_pop(0.0)
			_piece_nodes[sq] = fix_node

	_rebuild_rank_pads()


func set_greyscale(enabled: bool) -> void:
	if _viewport_mat == null:
		return
	if _grey_tween and _grey_tween.is_valid():
		_grey_tween.kill()
	var target: float = 0.90 if enabled else 0.0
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


func get_square_global_pos(sq: int) -> Vector2:
	if sq < 0 or sq >= ChessMergeBoard.CELL_COUNT or _camera == null or not _camera.is_inside_tree():
		return Vector2.ZERO
	var local_pt: Vector2 = _camera.unproject_position(_tile_top_center(sq) + Vector3(0.0, 0.72, 0.0))
	return get_global_transform_with_canvas() * local_pt


func _update_camera_framing() -> void:
	if _camera == null or not _camera.is_inside_tree():
		return
	var view_w: float = maxf(100.0, size.x)
	var view_h: float = maxf(100.0, size.y)
	var aspect: float = view_w / view_h

	var center := Vector3(1.5, 0.0, 1.5)
	var half_fov: float = deg_to_rad(_camera.fov * 0.5)
	var span_x: float = 4.70
	var span_z: float = 5.15
	var dist_w: float = (span_x * 0.5) / (tan(half_fov) * aspect)
	var dist_h: float = (span_z * 0.5 * 0.92) / tan(half_fov)
	var dist: float = maxf(dist_w, dist_h)

	var pitch_rad: float = deg_to_rad(66.0)
	var cam_offset := Vector3(0.0, dist * sin(pitch_rad), dist * cos(pitch_rad))
	_cam_base_pos = center + cam_offset
	_camera.position = _cam_base_pos
	_camera.look_at(center + Vector3(0.0, -0.04, 0.05), Vector3.UP)


func _rebuild_tiles(animate_intro: bool) -> void:
	_tile_nodes.clear()
	for c in _tiles_root.get_children():
		c.queue_free()

	var shadow_mesh := QuadMesh.new()
	shadow_mesh.size = Vector2(1.36, 1.36)
	var shadow_mat := StandardMaterial3D.new()
	shadow_mat.albedo_texture = _tex_soft_shadow
	shadow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shadow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	shadow_mat.render_priority = 0

	for y in range(4):
		for x in range(4):
			var tile := MeshInstance3D.new()
			tile.mesh = _tile_mesh
			tile.material_override = _mat_light_tile if ((x + y) % 2 == 0) else _mat_dark_tile
			tile.position = Vector3(float(x), 0.0, float(y))
			_tiles_root.add_child(tile)
			_tile_nodes[y * 4 + x] = tile

			var sh := MeshInstance3D.new()
			sh.mesh = shadow_mesh
			sh.material_override = shadow_mat
			sh.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
			sh.position = Vector3(float(x) + 0.03, -TILE_HEIGHT * 0.5 - 0.015, float(y) + 0.16)
			_tiles_root.add_child(sh)

			if animate_intro:
				var delay: float = float(x + y) * 0.020
				tile.position.y = 0.28
				tile.scale = Vector3(0.84, 0.84, 0.84)
				sh.scale = Vector3(0.75, 0.75, 0.75)
				var tw := tile.create_tween().set_parallel(true)
				tw.tween_property(tile, "position:y", 0.0, 0.22).set_delay(delay).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
				tw.tween_property(tile, "scale", Vector3.ONE, 0.20).set_delay(delay).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
				tw.tween_property(sh, "scale", Vector3.ONE, 0.22).set_delay(delay)


func _rebuild_all_pieces(animate_intro: bool) -> void:
	for pnode in _piece_nodes.values():
		pnode.queue_free()
	_piece_nodes.clear()
	if board == null:
		return

	for sq in range(ChessMergeBoard.CELL_COUNT):
		var tier: int = board.cells[sq]
		if tier > 0:
			var node := _spawn_piece_node(sq, tier)
			if animate_intro:
				node.play_spawn_pop(0.08 + float(sq / 4) * 0.032)
			_piece_nodes[sq] = node


func _spawn_piece_node(sq: int, tier: int) -> PieceNode:
	var node := PieceNode.new()
	_pieces_root.add_child(node)
	node.set_shadow_texture(_tex_piece_shadow)
	var row_y: int = sq / 4
	node.setup(ChessMergeBoard.tier_piece_code(tier), sq, row_y)
	node.position = _tile_top_center(sq)
	return node


func _rebuild_rank_pads() -> void:
	for c in _overlays_root.get_children():
		c.queue_free()
	if board == null:
		return
	for sq in range(ChessMergeBoard.CELL_COUNT):
		var tier: int = board.cells[sq]
		if tier >= 2:
			var col: Color = ChessMergeBoard.tier_glow_color(tier)
			var alpha: float = 0.55 if tier >= 6 else 0.34
			_add_tile_marker(sq, _tex_square_glow, Color(col.r, col.g, col.b, alpha), 0.96, 1)


func _add_tile_marker(sq: int, tex: Texture2D, col: Color, quad_size: float, priority: int) -> void:
	var mi := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(quad_size, quad_size)
	mi.mesh = q
	mi.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	mi.position = _tile_top_center(sq) + Vector3(0.0, 0.003 + float(priority) * 0.001, 0.0)

	var mat := StandardMaterial3D.new()
	if tex != null:
		mat.albedo_texture = tex
	mat.albedo_color = col
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.render_priority = priority
	mi.material_override = mat
	_overlays_root.add_child(mi)


func _pulse_tile_impact(sq: int, delay: float) -> void:
	if not _tile_nodes.has(sq):
		return
	var tile: MeshInstance3D = _tile_nodes[sq]
	if not is_instance_valid(tile):
		return
	var tw := tile.create_tween()
	tw.tween_interval(delay)
	tw.tween_property(tile, "position:y", -0.04, 0.055).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(tile, "position:y", 0.0, 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _spawn_merge_burst(sq: int, glow_col: Color, delay: float) -> void:
	var center: Vector3 = _tile_top_center(sq)
	var ring_mi := MeshInstance3D.new()
	var ring_quad := QuadMesh.new()
	ring_quad.size = Vector2(0.95, 0.95)
	ring_mi.mesh = ring_quad
	ring_mi.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	ring_mi.position = center + Vector3(0.0, 0.014, 0.0)
	ring_mi.scale = Vector3(0.32, 0.32, 1.0)
	ring_mi.visible = false

	var ring_mat := StandardMaterial3D.new()
	ring_mat.albedo_texture = _tex_ring
	ring_mat.albedo_color = Color(glow_col.r, glow_col.g, glow_col.b, 0.92) if glow_col.a > 0.0 else Color(1.0, 0.92, 0.72, 0.85)
	ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_mat.render_priority = 42
	ring_mi.material_override = ring_mat
	_overlays_root.add_child(ring_mi)

	var rtw := ring_mi.create_tween()
	rtw.tween_interval(delay)
	rtw.tween_callback(func(): ring_mi.visible = true)
	rtw.tween_property(ring_mi, "scale", Vector3(1.22, 1.22, 1.0), 0.24).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	rtw.parallel().tween_property(ring_mat, "albedo_color:a", 0.0, 0.24)
	rtw.tween_callback(ring_mi.queue_free)


func _tile_top_center(sq: int) -> Vector3:
	return Vector3(float(sq % 4), TILE_TOP_Y, float(sq / 4))


func _gui_input(event: InputEvent) -> void:
	if not input_enabled or board == null:
		return

	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_drag_active = true
				_drag_start = mb.position
			elif _drag_active:
				_commit_swipe(mb.position - _drag_start)
				_drag_active = false
	elif event is InputEventMouseMotion and _drag_active:
		var mm: InputEventMouseMotion = event
		var delta := mm.position - _drag_start
		if delta.length() >= SWIPE_THRESHOLD_PX * 1.15:
			_commit_swipe(delta)
			_drag_active = false
	elif event is InputEventScreenTouch:
		var st: InputEventScreenTouch = event
		if st.pressed:
			_drag_active = true
			_drag_start = st.position
		elif _drag_active:
			_commit_swipe(st.position - _drag_start)
			_drag_active = false
	elif event is InputEventScreenDrag and _drag_active:
		var sd: InputEventScreenDrag = event
		var delta := sd.position - _drag_start
		if delta.length() >= SWIPE_THRESHOLD_PX * 1.15:
			_commit_swipe(delta)
			_drag_active = false


func _unhandled_input(event: InputEvent) -> void:
	if not input_enabled or board == null:
		return
	if event.is_action_pressed("ui_left"):
		swipe_requested.emit(Vector2i(-1, 0))
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_right"):
		swipe_requested.emit(Vector2i(1, 0))
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_up"):
		swipe_requested.emit(Vector2i(0, -1))
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_down"):
		swipe_requested.emit(Vector2i(0, 1))
		get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed and not event.echo:
		var ek: InputEventKey = event
		match ek.keycode:
			KEY_A:
				swipe_requested.emit(Vector2i(-1, 0))
			KEY_D:
				swipe_requested.emit(Vector2i(1, 0))
			KEY_W:
				swipe_requested.emit(Vector2i(0, -1))
			KEY_S:
				swipe_requested.emit(Vector2i(0, 1))


func _commit_swipe(delta: Vector2) -> void:
	if delta.length() < SWIPE_THRESHOLD_PX:
		return
	if absf(delta.x) >= absf(delta.y):
		swipe_requested.emit(Vector2i(1 if delta.x > 0.0 else -1, 0))
	else:
		swipe_requested.emit(Vector2i(0, 1 if delta.y > 0.0 else -1))
