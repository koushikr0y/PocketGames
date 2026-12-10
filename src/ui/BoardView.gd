@warning_ignore("integer_division")
class_name BoardView
extends Control

## Seamless 3D tile board rendered inside a transparent SubViewport,
## with 3D raycast tap-to-select / tap-to-move and 2-stage 3D tile hints.

signal move_attempted(from_sq: int, to_sq: int)
signal piece_selected(sq: int)

const TILE_HEIGHT: float = 0.24
const TILE_TOP_Y: float = TILE_HEIGHT * 0.5

var state: ChessState = null
var legal_moves: PackedInt32Array = PackedInt32Array()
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
var _tile_nodes: Dictionary = {} # sq -> MeshInstance3D
var _board_plane: Plane = Plane(Vector3.UP, TILE_TOP_Y)
var _undo_delay_tween: Tween
var _pending_undo_flush: Callable

var _selected_sq: int = -1

var _last_from_sq: int = -1
var _last_to_sq: int = -1
var _hint_stage: int = 0
var _hint_from_sq: int = -1
var _hint_to_sq: int = -1
var _hint_pulse_time: float = 0.0
var _hint_materials: Array[Dictionary] = []

var _cam_base_pos: Vector3 = Vector3.ZERO
var _shake_time_left: float = 0.0
var _shake_duration: float = 0.0
var _shake_strength: float = 0.0


func _ready() -> void:
	_create_procedural_textures()
	_create_tile_resources()
	_setup_3d_viewport()

	resized.connect(_update_camera_framing)


func _process(delta: float) -> void:
	if _hint_stage > 0 and not _hint_materials.is_empty():
		_hint_pulse_time += delta * 4.2
		var pulse: float = 0.72 + 0.28 * (0.5 + 0.5 * sin(_hint_pulse_time))
		for entry in _hint_materials:
			var mat: StandardMaterial3D = entry.mat
			if is_instance_valid(mat):
				var c: Color = mat.albedo_color
				c.a = float(entry.base_alpha) * pulse
				mat.albedo_color = c

	if _shake_time_left > 0.0 and _camera != null:
		_shake_time_left = maxf(0.0, _shake_time_left - delta)
		if _shake_time_left <= 0.0:
			_camera.position = _cam_base_pos
		else:
			var decay: float = _shake_time_left / maxf(0.001, _shake_duration)
			var amp: float = _shake_strength * decay
			_camera.position = _cam_base_pos + Vector3(
				randf_range(-amp, amp),
				randf_range(-amp * 0.5, amp * 0.5),
				randf_range(-amp, amp)
			)


func _create_procedural_textures() -> void:
	# Smooth anti-aliased disc (used for piece shadows, dots, drag highlights)
	var sz: int = 128
	var c := float(sz - 1) * 0.5

	var img_disc := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var img_piece_sh := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var img_ring := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var img_shadow := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var img_sq := Image.create(sz, sz, false, Image.FORMAT_RGBA8)

	for y in range(sz):
		for x in range(sz):
			var dx: float = (float(x) - c) / c
			var dy: float = (float(y) - c) / c
			var r: float = sqrt(dx * dx + dy * dy)

			# Solid soft-edge circle (dots / markers)
			var a_disc: float = clampf((0.92 - r) * 14.0, 0.0, 1.0)
			img_disc.set_pixel(x, y, Color(1, 1, 1, a_disc))

			# Smooth soft contact shadow for pieces (visible soft penumbra without hard edges)
			var a_psh: float = 1.0 - smoothstep_f(0.32, 0.98, r)
			img_piece_sh.set_pixel(x, y, Color(1, 1, 1, a_psh))

			# Capture ring
			var ring_dist: float = absf(r - 0.78)
			var a_ring: float = clampf((0.12 - ring_dist) * 18.0, 0.0, 1.0)
			img_ring.set_pixel(x, y, Color(1, 1, 1, a_ring))

			# Soft radial board drop shadow
			var s_r: float = maxf(absf(dx), absf(dy)) * 0.5 + r * 0.5
			var a_sh: float = clampf(1.0 - smoothstep_f(0.45, 0.98, s_r), 0.0, 1.0)
			img_shadow.set_pixel(x, y, Color(0, 0, 0, a_sh * 0.42))

			# Square glow outline
			var box_d: float = maxf(absf(dx), absf(dy))
			var a_sq: float = 0.85 if box_d > 0.82 and box_d <= 0.98 else 0.18
			if box_d > 0.98:
				a_sq = 0.0
			img_sq.set_pixel(x, y, Color(1, 1, 1, a_sq))

	_tex_disc = ImageTexture.create_from_image(img_disc)
	_tex_piece_shadow = ImageTexture.create_from_image(img_piece_sh)
	_tex_ring = ImageTexture.create_from_image(img_ring)
	_tex_soft_shadow = ImageTexture.create_from_image(img_shadow)
	_tex_square_glow = ImageTexture.create_from_image(img_sq)


static func smoothstep_f(e0: float, e1: float, x: float) -> float:
	var t: float = clampf((x - e0) / maxf(0.0001, e1 - e0), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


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
		// Top face: soft center brightness + crisp micro-bevel seam so adjacent 3D tiles read clearly with zero gaps
		vec2 d = abs(UV - vec2(0.5)) * 2.0;
		float edge = max(d.x, d.y);
		float center_glow = 1.0 + 0.05 * (1.0 - length(UV - vec2(0.5)));
		float bevel = mix(1.0, 0.87, smoothstep(0.93, 1.0, edge));
		ALBEDO = top_color.rgb * center_glow * bevel;
		ROUGHNESS = 0.45;
		SPECULAR = 0.30;
	} else {
		// Vertical 3D side lip with top-to-bottom shading (independent of face UV orientation)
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
	# MSAA on a transparent SubViewport under mobile GLES3 can fail FBO creation or crash drivers
	_viewport.msaa_3d = Viewport.MSAA_DISABLED if OS.has_feature("mobile") else Viewport.MSAA_4X
	_viewport_container.add_child(_viewport)

	_world_root = Node3D.new()
	_viewport.add_child(_world_root)

	# Soft ambient + warm top-left directional lighting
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


func _cancel_pending_undo(flush_pieces: bool) -> void:
	if _undo_delay_tween and _undo_delay_tween.is_valid():
		_undo_delay_tween.kill()
	_undo_delay_tween = null
	if flush_pieces and _pending_undo_flush.is_valid():
		var cb := _pending_undo_flush
		_pending_undo_flush = Callable()
		cb.call()
	else:
		_pending_undo_flush = Callable()


func set_puzzle_state(new_state: ChessState, clear_last_move: bool = true, animate_intro: bool = false) -> void:
	_cancel_pending_undo(false)
	state = new_state
	_selected_sq = -1
	clear_hint()
	if clear_last_move:
		_last_from_sq = -1
		_last_to_sq = -1

	_rebuild_tiles(animate_intro)
	_update_camera_framing()
	_rebuild_all_pieces(animate_intro)
	refresh_legal_moves()
	_rebuild_overlays()


func refresh_legal_moves() -> void:
	if state == null or state.turn != ChessConstants.WHITE:
		legal_moves = PackedInt32Array()
	else:
		legal_moves = state.generate_legal_moves()


func apply_visual_move(m: int, new_state: ChessState) -> void:
	_cancel_pending_undo(true)
	var from_sq: int = ChessConstants.move_from(m)
	var to_sq: int = ChessConstants.move_to(m)
	var promo: int = ChessConstants.move_promo(m)
	var is_capture: bool = _piece_nodes.has(to_sq)

	_last_from_sq = from_sq
	_last_to_sq = to_sq
	_selected_sq = -1
	clear_hint()
	state = new_state

	if is_capture:
		var cap_node: PieceNode = _piece_nodes[to_sq]
		_piece_nodes.erase(to_sq)
		cap_node.play_captured_pop()
		_spawn_capture_burst(to_sq)
		shake_camera(0.032, 0.14)

	if _piece_nodes.has(from_sq):
		var pnode: PieceNode = _piece_nodes[from_sq]
		_piece_nodes.erase(from_sq)
		_piece_nodes[to_sq] = pnode
		var ty: int = state.sq_y(to_sq)
		pnode.square = to_sq
		pnode.set_row_priority(ty)
		if promo != ChessConstants.TYPE_NONE:
			pnode.setup(state.board[to_sq], to_sq, ty)
		var is_knight: bool = (state.board[to_sq] & 7) == ChessConstants.TYPE_KNIGHT
		var arc_h: float = 0.36 if is_knight else (0.28 if is_capture else 0.20)
		var move_dur: float = 0.25
		var cam_basis: Basis = _camera.global_transform.basis if _camera != null and _camera.is_inside_tree() else Basis.IDENTITY
		pnode.move_to_world(_tile_top_center(to_sq), move_dur, arc_h, cam_basis, is_capture)
		_pulse_tile_impact(to_sq, move_dur * 0.90)
		if not is_capture:
			_spawn_landing_ripple(to_sq, move_dur * 0.90)
	else:
		_rebuild_all_pieces(false)

	refresh_legal_moves()
	_rebuild_overlays()


func apply_undo_snapshot(snap: Dictionary, prev_last_from: int = -1, prev_last_to: int = -1) -> void:
	_cancel_pending_undo(true)
	var pre_white_state: ChessState = snap.get("state", null)
	if pre_white_state == null:
		return

	var w_move: int = int(snap.get("white_move", 0))
	var ai_move: int = int(snap.get("ai_move", 0))
	var post_white_state: ChessState = snap.get("post_white_state", null)

	_selected_sq = -1
	clear_hint()
	_last_from_sq = prev_last_from
	_last_to_sq = prev_last_to
	state = pre_white_state.clone()
	refresh_legal_moves()
	_rebuild_overlays()

	var cam_basis: Basis = _camera.global_transform.basis if _camera != null and _camera.is_inside_tree() else Basis.IDENTITY
	if ai_move != 0 and post_white_state != null:
		_reverse_single_move(ai_move, post_white_state, 0.18, cam_basis, true)
		_pending_undo_flush = func() -> void:
			_reverse_single_move(w_move, pre_white_state, 0.0, cam_basis, false)
		_undo_delay_tween = create_tween()
		_undo_delay_tween.tween_interval(0.16)
		_undo_delay_tween.tween_callback(func() -> void:
			_pending_undo_flush = Callable()
			_reverse_single_move(w_move, pre_white_state, 0.24, cam_basis, true)
		)
	elif w_move != 0:
		_reverse_single_move(w_move, pre_white_state, 0.24, cam_basis, true)
	else:
		_rebuild_all_pieces(false)


func _reverse_single_move(m: int, pre_state: ChessState, duration: float, cam_basis: Basis, with_fx: bool) -> void:
	if m == 0 or pre_state == null:
		return
	var from_sq: int = ChessConstants.move_from(m)
	var to_sq: int = ChessConstants.move_to(m)
	var promo: int = ChessConstants.move_promo(m)
	var restored_piece: int = pre_state.board[from_sq]
	var uncaptured_piece: int = pre_state.board[to_sq]

	if _piece_nodes.has(to_sq):
		var pnode: PieceNode = _piece_nodes[to_sq]
		_piece_nodes.erase(to_sq)
		_piece_nodes[from_sq] = pnode
		var ty: int = pre_state.sq_y(from_sq)
		pnode.square = from_sq
		pnode.set_row_priority(ty)
		if promo != ChessConstants.TYPE_NONE and restored_piece != ChessConstants.EMPTY:
			pnode.setup(restored_piece, from_sq, ty)
		var is_knight: bool = (restored_piece & 7) == ChessConstants.TYPE_KNIGHT
		var arc_h: float = 0.34 if is_knight else 0.22
		pnode.move_to_world(_tile_top_center(from_sq), duration, arc_h, cam_basis, false)
		if with_fx and duration > 0.0:
			_pulse_tile_impact(from_sq, duration * 0.90)
			_spawn_landing_ripple(from_sq, duration * 0.90)
	else:
		# Safety fallback if visual node wasn't tracked at to_sq
		for sq in _piece_nodes.keys():
			_piece_nodes[sq].queue_free()
		_piece_nodes.clear()
		var tmp_state := state
		state = pre_state
		_rebuild_all_pieces(false)
		state = tmp_state
		return

	if uncaptured_piece != ChessConstants.EMPTY:
		var cap_node := PieceNode.new()
		_pieces_root.add_child(cap_node)
		cap_node.set_shadow_texture(_tex_piece_shadow)
		var cap_y: int = pre_state.sq_y(to_sq)
		cap_node.setup(uncaptured_piece, to_sq, cap_y)
		cap_node.position = _tile_top_center(to_sq)
		if with_fx and duration > 0.0:
			cap_node.play_spawn_pop(duration * 0.28)
		_piece_nodes[to_sq] = cap_node


func shake_camera(strength: float, duration: float) -> void:
	_shake_strength = strength
	_shake_duration = duration
	_shake_time_left = duration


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


func trigger_check_feedback(king_sq: int) -> void:
	shake_camera(0.055, 0.20)
	if king_sq >= 0 and _piece_nodes.has(king_sq):
		var k_node: PieceNode = _piece_nodes[king_sq]
		k_node.play_check_shudder()


func _spawn_capture_burst(sq: int) -> void:
	if state == null or sq < 0 or not state.is_sq_valid(sq):
		return
	var center: Vector3 = _tile_top_center(sq)

	var ring_mi := MeshInstance3D.new()
	var ring_quad := QuadMesh.new()
	ring_quad.size = Vector2(0.95, 0.95)
	ring_mi.mesh = ring_quad
	ring_mi.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	ring_mi.position = center + Vector3(0.0, 0.012, 0.0)
	ring_mi.scale = Vector3(0.32, 0.32, 1.0)

	var ring_mat := StandardMaterial3D.new()
	ring_mat.albedo_texture = _tex_ring
	ring_mat.albedo_color = Color(1.0, 0.92, 0.72, 0.88)
	ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_mat.render_priority = 42
	ring_mi.material_override = ring_mat
	_overlays_root.add_child(ring_mi)

	var rtw := ring_mi.create_tween().set_parallel(true)
	rtw.tween_property(ring_mi, "scale", Vector3(1.25, 1.25, 1.0), 0.28).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	rtw.tween_property(ring_mat, "albedo_color:a", 0.0, 0.28)
	rtw.chain().tween_callback(ring_mi.queue_free)

	var dust_quad := QuadMesh.new()
	dust_quad.size = Vector2(0.14, 0.14)
	for i in range(6):
		var ang: float = float(i) * (TAU / 6.0) + 0.3
		var dir := Vector3(cos(ang), 0.18, sin(ang))
		var dp := MeshInstance3D.new()
		dp.mesh = dust_quad
		dp.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
		dp.position = center + Vector3(0.0, 0.04, 0.08)

		var d_mat := StandardMaterial3D.new()
		d_mat.albedo_texture = _tex_disc
		d_mat.albedo_color = Color(0.98, 0.92, 0.78, 0.85)
		d_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		d_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		d_mat.render_priority = 44
		dp.material_override = d_mat
		_overlays_root.add_child(dp)

		var dtw := dp.create_tween().set_parallel(true)
		dtw.tween_property(dp, "position", dp.position + dir * 0.45, 0.30).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		dtw.tween_property(dp, "scale", Vector3(0.25, 0.25, 0.25), 0.30)
		dtw.tween_property(d_mat, "albedo_color:a", 0.0, 0.30)
		dtw.chain().tween_callback(dp.queue_free)


func show_hint_stage(m: int, stage: int) -> void:
	if state == null or m == 0:
		return
	_hint_from_sq = ChessConstants.move_from(m)
	_hint_to_sq = ChessConstants.move_to(m)
	_hint_stage = clampi(stage, 0, 2)
	_hint_pulse_time = 0.0
	_rebuild_overlays()


func clear_hint() -> void:
	_hint_stage = 0
	_hint_from_sq = -1
	_hint_to_sq = -1
	_hint_materials.clear()


func clear_selection() -> void:
	if _selected_sq != -1:
		if _piece_nodes.has(_selected_sq):
			_piece_nodes[_selected_sq].set_selected(false)
		_selected_sq = -1
		_rebuild_overlays()


func play_checkmate_effect(king_sq: int) -> void:
	if state == null or king_sq < 0 or not state.is_sq_valid(king_sq):
		return

	shake_camera(0.095, 0.30)

	# Topple & fade the defeated Black King
	if _piece_nodes.has(king_sq) and _camera != null and _camera.is_inside_tree():
		var king_node: PieceNode = _piece_nodes[king_sq]
		king_node.play_defeat_animation(_camera.global_transform.basis)

	var center: Vector3 = _tile_top_center(king_sq)

	# Expanding crimson shockwave ring on the King's tile
	var ring_mi := MeshInstance3D.new()
	var ring_quad := QuadMesh.new()
	ring_quad.size = Vector2(1.0, 1.0)
	ring_mi.mesh = ring_quad
	ring_mi.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	ring_mi.position = center + Vector3(0.0, 0.014, 0.0)
	ring_mi.scale = Vector3(0.35, 0.35, 1.0)

	var ring_mat := StandardMaterial3D.new()
	ring_mat.albedo_texture = _tex_ring
	ring_mat.albedo_color = Color(1.0, 0.22, 0.22, 0.95)
	ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_mat.render_priority = 45
	ring_mi.material_override = ring_mat
	_overlays_root.add_child(ring_mi)

	var rtw := ring_mi.create_tween().set_parallel(true)
	rtw.tween_property(ring_mi, "scale", Vector3(1.9, 1.9, 1.0), 0.48).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	rtw.tween_property(ring_mat, "albedo_color:a", 0.0, 0.48).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	rtw.chain().tween_callback(ring_mi.queue_free)

	# Radial burst sparks + celebratory confetti
	var spark_quad := QuadMesh.new()
	spark_quad.size = Vector2(0.16, 0.16)
	var colors: Array[Color] = [
		Color(1.0, 0.24, 0.24, 0.96),
		Color(1.0, 0.84, 0.26, 0.96),
		Color(0.36, 0.95, 0.65, 0.96),
		Color(1.0, 1.0, 1.0, 0.96),
	]
	for i in range(14):
		var ang: float = float(i) * (TAU / 14.0) + randf_range(-0.15, 0.15)
		var speed_r: float = randf_range(0.65, 1.15)
		var lift_y: float = randf_range(0.28, 0.65)
		var dir := Vector3(cos(ang) * speed_r, lift_y, sin(ang) * speed_r)
		var sp := MeshInstance3D.new()
		sp.mesh = spark_quad
		sp.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
		sp.position = center + Vector3(0.0, 0.06, 0.10)

		var sp_mat := StandardMaterial3D.new()
		sp_mat.albedo_texture = _tex_disc
		sp_mat.albedo_color = colors[i % colors.size()]
		sp_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		sp_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		sp_mat.render_priority = 50
		sp.material_override = sp_mat
		_overlays_root.add_child(sp)

		var stw := sp.create_tween().set_parallel(true)
		stw.tween_property(sp, "position", sp.position + dir, 0.60).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		stw.tween_property(sp, "scale", Vector3(0.25, 0.25, 0.25), 0.60)
		stw.tween_property(sp_mat, "albedo_color:a", 0.0, 0.60).set_delay(0.15)
		stw.chain().tween_callback(sp.queue_free)


func _update_camera_framing() -> void:
	if state == null or _camera == null or not _camera.is_inside_tree():
		return
	var view_w: float = maxf(100.0, size.x)
	var view_h: float = maxf(100.0, size.y)
	var aspect: float = view_w / view_h

	var center := Vector3(float(state.width - 1) * 0.5, 0.0, float(state.height - 1) * 0.5)
	var half_fov: float = deg_to_rad(_camera.fov * 0.5)

	# Fit board cleanly with room for 3D bottom slab + tall King sprites at row 0
	var span_x: float = float(state.width) + 0.70
	var span_z: float = float(state.height) + 1.15
	var dist_w: float = (span_x * 0.5) / (tan(half_fov) * aspect)
	var dist_h: float = (span_z * 0.5 * 0.92) / tan(half_fov)
	var dist: float = maxf(dist_w, dist_h)

	# 66° pitch + 20° FOV keeps squares uniform while preserving crisp 3D front slab depth
	var pitch_rad: float = deg_to_rad(66.0)
	var cam_offset := Vector3(0.0, dist * sin(pitch_rad), dist * cos(pitch_rad))
	_cam_base_pos = center + cam_offset
	_camera.position = _cam_base_pos
	_camera.look_at(center + Vector3(0.0, -0.04, 0.05), Vector3.UP)


func _rebuild_tiles(animate_intro: bool = false) -> void:
	_tile_nodes.clear()
	for c in _tiles_root.get_children():
		c.queue_free()
	if state == null:
		return

	var shadow_mesh := QuadMesh.new()
	shadow_mesh.size = Vector2(1.36, 1.36)
	var shadow_mat := StandardMaterial3D.new()
	shadow_mat.albedo_texture = _tex_soft_shadow
	shadow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shadow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	shadow_mat.render_priority = 0

	for y in range(state.height):
		for x in range(state.width):
			if not state.is_xy_valid(x, y):
				continue

			# Seamless 3D tile block at exact integer coordinates (1.0 x 1.0 footprint -> zero gaps)
			var tile := MeshInstance3D.new()
			tile.mesh = _tile_mesh
			tile.material_override = _mat_light_tile if ((x + y) % 2 == 0) else _mat_dark_tile
			tile.position = Vector3(float(x), 0.0, float(y))
			_tiles_root.add_child(tile)
			_tile_nodes[y * state.width + x] = tile

			# Soft ground drop shadow beneath each active tile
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


func _rebuild_all_pieces(animate_intro: bool = false) -> void:
	for pnode in _piece_nodes.values():
		pnode.queue_free()
	_piece_nodes.clear()
	if state == null:
		return

	for sq in range(state.width * state.height):
		var p: int = state.board[sq]
		if p != ChessConstants.EMPTY:
			var node := PieceNode.new()
			_pieces_root.add_child(node)
			node.set_shadow_texture(_tex_piece_shadow)
			var row_y: int = state.sq_y(sq)
			node.setup(p, sq, row_y)
			node.position = _tile_top_center(sq)
			if animate_intro:
				node.play_spawn_pop(0.08 + float(row_y) * 0.032)
			_piece_nodes[sq] = node


func _rebuild_overlays() -> void:
	_hint_materials.clear()
	for c in _overlays_root.get_children():
		c.queue_free()
	if state == null:
		return

	# Last move highlight
	for sq in [_last_from_sq, _last_to_sq]:
		if sq >= 0 and state.is_sq_valid(sq):
			_add_tile_marker(sq, null, Color(1.0, 0.85, 0.25, 0.26), 0.96, 1)

	# King in check glow
	for color in [ChessConstants.BLACK, ChessConstants.WHITE]:
		if state.is_in_check(color):
			var ksq: int = state.black_king_sq if color == ChessConstants.BLACK else state.white_king_sq
			if ksq >= 0:
				_add_tile_marker(ksq, _tex_disc, Color(0.95, 0.16, 0.16, 0.48), 0.88, 2)

	# 2-stage progressive Hint highlights (Stage 1: piece square in blue; Stage 2: + landing square in cyan-blue)
	if _hint_stage >= 1 and _hint_from_sq >= 0 and state.is_sq_valid(_hint_from_sq):
		_add_hint_marker(_hint_from_sq, null, Color(0.17, 0.50, 1.0, 0.44), 0.96, 2)
		_add_hint_marker(_hint_from_sq, _tex_square_glow, Color(0.40, 0.70, 1.0, 0.95), 0.98, 2)

	if _hint_stage >= 2 and _hint_to_sq >= 0 and state.is_sq_valid(_hint_to_sq):
		_add_hint_marker(_hint_to_sq, null, Color(0.09, 0.78, 1.0, 0.44), 0.96, 2)
		_add_hint_marker(_hint_to_sq, _tex_square_glow, Color(0.52, 0.95, 1.0, 0.95), 0.98, 2)
		_add_hint_marker(_hint_to_sq, _tex_disc, Color(1.0, 1.0, 1.0, 0.58), 0.34, 2)

	# Tap selection highlight + legal move indicators
	if _selected_sq != -1:
		if _hint_stage == 0 or _selected_sq != _hint_from_sq:
			_add_tile_marker(_selected_sq, _tex_square_glow, Color(1.0, 0.82, 0.22, 0.85), 0.98, 2)

		var targets := _legal_targets_for(_selected_sq)
		if SaveManager.show_legal_dots:
			for tsq in targets:
				if state.board[tsq] != ChessConstants.EMPTY:
					_add_tile_marker(tsq, _tex_ring, Color(0.14, 0.14, 0.14, 0.42), 0.88, 2)
				else:
					_add_tile_marker(tsq, _tex_disc, Color(0.14, 0.14, 0.14, 0.32), 0.32, 2)


func _add_hint_marker(sq: int, tex: Texture2D, col: Color, quad_size: float, priority: int) -> void:
	var mat := _add_tile_marker(sq, tex, col, quad_size, priority)
	_hint_materials.append({ "mat": mat, "base_alpha": col.a })


func _add_tile_marker(sq: int, tex: Texture2D, col: Color, quad_size: float, priority: int) -> StandardMaterial3D:
	var mi := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(quad_size, quad_size)
	mi.mesh = q
	mi.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	mi.position = _tile_top_center(sq) + Vector3(0.0, 0.002 + float(priority) * 0.001, 0.0)

	var mat := StandardMaterial3D.new()
	if tex != null:
		mat.albedo_texture = tex
	mat.albedo_color = col
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.render_priority = priority
	mi.material_override = mat
	_overlays_root.add_child(mi)
	return mat


func _tile_top_center(sq: int) -> Vector3:
	var x: int = sq % state.width
	var y: int = sq / state.width
	return Vector3(float(x), TILE_TOP_Y, float(y))


func _pulse_tile_impact(sq: int, delay: float) -> void:
	if not _tile_nodes.has(sq):
		return
	var tile: MeshInstance3D = _tile_nodes[sq]
	if not is_instance_valid(tile):
		return
	var tw := tile.create_tween()
	tw.tween_interval(delay)
	tw.tween_property(tile, "position:y", -0.036, 0.055).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(tile, "position:y", 0.0, 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _spawn_landing_ripple(sq: int, delay: float) -> void:
	if state == null or sq < 0 or not state.is_sq_valid(sq):
		return
	var ring_mi := MeshInstance3D.new()
	var ring_quad := QuadMesh.new()
	ring_quad.size = Vector2(0.88, 0.88)
	ring_mi.mesh = ring_quad
	ring_mi.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	ring_mi.position = _tile_top_center(sq) + Vector3(0.0, 0.008, 0.0)
	ring_mi.scale = Vector3(0.30, 0.30, 1.0)
	ring_mi.visible = false

	var ring_mat := StandardMaterial3D.new()
	ring_mat.albedo_texture = _tex_ring
	ring_mat.albedo_color = Color(1.0, 0.96, 0.84, 0.48)
	ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_mat.render_priority = 40
	ring_mi.material_override = ring_mat
	_overlays_root.add_child(ring_mi)

	var rtw := ring_mi.create_tween()
	rtw.tween_interval(delay)
	rtw.tween_callback(func(): ring_mi.visible = true)
	rtw.tween_property(ring_mi, "scale", Vector3(1.04, 1.04, 1.0), 0.22).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	rtw.parallel().tween_property(ring_mat, "albedo_color:a", 0.0, 0.22)
	rtw.tween_callback(ring_mi.queue_free)


func _raycast_board(pos: Vector2) -> Dictionary:
	if state == null or _camera == null:
		return { "hit": false, "world": Vector3.ZERO, "sq": -1 }
	var ro: Vector3 = _camera.project_ray_origin(pos)
	var rd: Vector3 = _camera.project_ray_normal(pos)
	var hit: Variant = _board_plane.intersects_ray(ro, rd)
	if not (hit is Vector3):
		return { "hit": false, "world": Vector3.ZERO, "sq": -1 }
	var wpos: Vector3 = hit
	var gx: int = int(round(wpos.x))
	var gy: int = int(round(wpos.z))
	var sq: int = (gy * state.width + gx) if state.is_xy_valid(gx, gy) else -1
	return { "hit": true, "world": wpos, "sq": sq }


func _is_legal_move_pair(from_sq: int, to_sq: int) -> bool:
	for m in legal_moves:
		if ChessConstants.move_from(m) == from_sq and ChessConstants.move_to(m) == to_sq:
			return true
	return false


func _legal_targets_for(from_sq: int) -> Array[int]:
	var targets: Array[int] = []
	for m in legal_moves:
		if ChessConstants.move_from(m) == from_sq:
			var to_sq: int = ChessConstants.move_to(m)
			if not targets.has(to_sq):
				targets.append(to_sq)
	return targets


func _gui_input(event: InputEvent) -> void:
	if not input_enabled or state == null or state.turn != ChessConstants.WHITE:
		return

	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			_handle_pointer_down(mb.position)


func _pick_white_piece_at(pos: Vector2, ray_sq: int) -> int:
	# 1. Exact tile hit on a White piece takes priority
	if ray_sq != -1:
		var p: int = state.board[ray_sq]
		if p != ChessConstants.EMPTY and ChessConstants.piece_color(p) == ChessConstants.WHITE:
			return ray_sq

	# 2. Screen-space hit check for upper body/crown of tall White pieces (front rows first)
	if not _camera.is_inside_tree():
		return -1
	var unit_px: float = (
		_camera.unproject_position(Vector3(1.0, TILE_TOP_Y, 0.0))
		- _camera.unproject_position(Vector3(0.0, TILE_TOP_Y, 0.0))
	).length()
	var best_sq: int = -1
	var best_row: int = -1
	for sq in _piece_nodes.keys():
		var p: int = state.board[int(sq)]
		if p == ChessConstants.EMPTY or ChessConstants.piece_color(p) != ChessConstants.WHITE:
			continue
		var base_screen: Vector2 = _camera.unproject_position(_tile_top_center(int(sq)) + Vector3(0.0, 0.0, 0.14))
		var dx: float = absf(pos.x - base_screen.x)
		var dy_above: float = base_screen.y - pos.y # positive when pointer is above piece base
		if dx <= unit_px * 0.44 and dy_above >= -unit_px * 0.22 and dy_above <= unit_px * 1.15:
			var row_y: int = state.sq_y(int(sq))
			if row_y > best_row:
				best_row = row_y
				best_sq = int(sq)
	return best_sq


func _handle_pointer_down(pos: Vector2) -> void:
	var rc := _raycast_board(pos)
	var sq: int = int(rc.sq)

	# Tap-selected piece moving to tapped legal square
	if _selected_sq != -1 and sq != -1 and _is_legal_move_pair(_selected_sq, sq):
		var src: int = _selected_sq
		if _piece_nodes.has(_selected_sq):
			_piece_nodes[_selected_sq].set_selected(false)
		_selected_sq = -1
		_rebuild_overlays()
		move_attempted.emit(src, sq)
		return

	# Tapping a White piece toggles selection cleanly in place
	var picked_sq: int = _pick_white_piece_at(pos, sq)
	if picked_sq != -1:
		var prev_sq: int = _selected_sq
		if prev_sq != -1 and _piece_nodes.has(prev_sq):
			_piece_nodes[prev_sq].set_selected(false)
		_selected_sq = -1 if prev_sq == picked_sq else picked_sq
		if _selected_sq != -1 and _piece_nodes.has(_selected_sq):
			_piece_nodes[_selected_sq].set_selected(true)
		piece_selected.emit(_selected_sq)
		_rebuild_overlays()
		return

	if _selected_sq != -1:
		if _piece_nodes.has(_selected_sq):
			_piece_nodes[_selected_sq].set_selected(false)
		_selected_sq = -1
		piece_selected.emit(-1)
		_rebuild_overlays()
