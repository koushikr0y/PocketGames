@warning_ignore("integer_division")
class_name MorphChainBoardView
extends Control

## 3D portrait board renderer for Morph Chain:
## cutout wood tiles, golden active-piece halo, legal capture target rings,
## morph pop animations, 2-stage Hint overlays, and greyscale dead-end state.

signal capture_requested(to_sq: int)

var board: MorphChainBoard = null
var input_enabled: bool = true

var _vp_container: SubViewportContainer
var _vp_mat: ShaderMaterial
var _grey_tween: Tween
var _viewport: SubViewport
var _camera: Camera3D
var _tiles_root: Node3D
var _overlays_root: Node3D
var _pieces_root: Node3D
var _hint_arrow: HintArrow

var _textures: Dictionary = {}
var _tile_res: Dictionary = {}
var _enemy_nodes: Dictionary = {} # sq -> PieceNode
var _active_node: PieceNode = null

var _cam_base_pos: Vector3 = Vector3.ZERO
var _shake_time_left: float = 0.0
var _shake_duration: float = 0.0
var _shake_strength: float = 0.0
var _hint_target_sq: int = -1
var _hint_stage: int = 0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	_textures = Board3DAssets.create_procedural_textures()
	_tile_res = Board3DAssets.create_tile_resources()

	var bundle := Board3DAssets.setup_3d_viewport_bundle(self)
	_vp_container = bundle["viewport_container"]
	_vp_mat = bundle["viewport_mat"]
	_viewport = bundle["viewport"]
	_camera = bundle["camera"]
	_tiles_root = bundle["tiles_root"]
	_overlays_root = bundle["overlays_root"]
	_pieces_root = bundle["pieces_root"]

	_hint_arrow = HintArrow.new()
	_hint_arrow.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hint_arrow.visible = false
	add_child(_hint_arrow)

	resized.connect(_on_resized)
	call_deferred("_on_resized")


func _process(delta: float) -> void:
	if _shake_time_left > 0.0 and _camera != null:
		_shake_time_left = maxf(0.0, _shake_time_left - delta)
		var t: float = _shake_time_left / maxf(0.001, _shake_duration)
		var amp: float = _shake_strength * t
		_camera.position = _cam_base_pos + Vector3(randf_range(-amp, amp), randf_range(-amp * 0.6, amp * 0.6), 0.0)
		if _shake_time_left <= 0.0:
			_camera.position = _cam_base_pos


func _on_resized() -> void:
	if _viewport == null or _camera == null:
		return
	var w: int = board.width if board != null else 5
	var h: int = board.height if board != null else 5
	_cam_base_pos = Board3DAssets.frame_camera(_camera, Vector2(_viewport.size), w, h, 0.72, 1.15)
	_refresh_hint_arrow()


func set_board(p_board: MorphChainBoard) -> void:
	board = p_board
	clear_hint()
	set_greyscale(false)
	_rebuild_all()
	_on_resized()


func refresh_overlays() -> void:
	_clear_node_children(_overlays_root)
	if board == null:
		return

	# Active white piece pedestal glow
	if board.is_tile_valid(board.active_sq):
		_add_overlay_quad(
			board.active_sq,
			Vector2(0.94, 0.94),
			Board3DAssets.TILE_TOP_Y + 0.004,
			_textures["square_glow"],
			Color(1.0, 0.85, 0.28, 0.78),
			2
		)

	# Legal capture targets (bold green rings under attackable pieces)
	for target_sq in board.get_legal_captures():
		_add_overlay_quad(
			target_sq,
			Vector2(0.92, 0.92),
			Board3DAssets.TILE_TOP_Y + 0.005,
			_textures["ring"],
			Color(0.18, 0.86, 0.45, 0.94),
			3
		)

	# Hint Stage 1/2 highlight ring on recommended target
	if _hint_stage >= 1 and _hint_target_sq >= 0 and board.enemies.has(_hint_target_sq):
		_add_overlay_quad(
			_hint_target_sq,
			Vector2(0.96, 0.96),
			Board3DAssets.TILE_TOP_Y + 0.007,
			_textures["square_glow"],
			Color(0.24, 0.90, 1.0, 0.92),
			4
		)


func show_hint_target(target_sq: int, stage: int) -> void:
	_hint_target_sq = target_sq
	_hint_stage = stage
	refresh_overlays()
	_refresh_hint_arrow()


func clear_hint() -> void:
	_hint_target_sq = -1
	_hint_stage = 0
	if _hint_arrow != null:
		_hint_arrow.clear_hint()
	refresh_overlays()


func play_capture_animation(rec: Dictionary, on_done: Callable) -> void:
	clear_hint()
	var to_sq: int = int(rec.get("captured_sq", -1))
	var cap_type: int = int(rec.get("captured_type", ChessConstants.TYPE_QUEEN))
	if board == null or to_sq < 0 or _active_node == null:
		if on_done.is_valid():
			on_done.call()
		return

	var dst_world := Board3DAssets.grid_to_world(to_sq, board.width, board.height, Board3DAssets.TILE_TOP_Y)
	var row_y: int = to_sq / board.width

	var cam_b: Basis = _camera.global_transform.basis if _camera != null else Basis.IDENTITY
	if _enemy_nodes.has(to_sq):
		var victim: PieceNode = _enemy_nodes[to_sq]
		_enemy_nodes.erase(to_sq)
		if is_instance_valid(victim):
			victim.play_captured_pop()

	_active_node.set_row_priority(row_y)
	_active_node.move_to_world(dst_world, 0.22, 0.24, cam_b, true)
	var tw := create_tween()
	tw.tween_interval(0.24)
	tw.tween_callback(func():
		if is_instance_valid(_active_node):
			_active_node.setup(ChessConstants.make_piece(ChessConstants.WHITE, cap_type), to_sq, row_y)
			_active_node.play_spawn_pop(0.0)
		refresh_overlays()
		if on_done.is_valid():
			on_done.call()
	)


func sync_pieces_from_board() -> void:
	_rebuild_pieces()
	refresh_overlays()


func trigger_shake(strength: float = 0.055, duration: float = 0.16) -> void:
	_shake_strength = strength
	_shake_duration = duration
	_shake_time_left = duration


func set_greyscale(enabled: bool) -> void:
	if _vp_mat == null:
		return
	if _grey_tween and _grey_tween.is_valid():
		_grey_tween.kill()
	var target: float = 1.0 if enabled else 0.0
	_grey_tween = create_tween()
	_grey_tween.tween_method(
		func(v: float): _vp_mat.set_shader_parameter("desaturate", v),
		float(_vp_mat.get_shader_parameter("desaturate")),
		target,
		0.32
	)


func _gui_input(event: InputEvent) -> void:
	if not input_enabled or board == null:
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var sq := Board3DAssets.pick_square_from_screen(
			_camera, size, Vector2(_viewport.size), event.position, board.width, board.height
		)
		if sq >= 0 and board.get_legal_captures().has(sq):
			capture_requested.emit(sq)
			accept_event()


func _rebuild_all() -> void:
	_clear_node_children(_tiles_root)
	_rebuild_tiles()
	_rebuild_pieces()
	refresh_overlays()


func _rebuild_tiles() -> void:
	if board == null:
		return
	var tile_mesh: BoxMesh = _tile_res["tile_mesh"]
	var mat_light: ShaderMaterial = _tile_res["mat_light"]
	var mat_dark: ShaderMaterial = _tile_res["mat_dark"]
	var sh_mesh := Board3DAssets.make_flat_quad_mesh(Vector2(1.26, 1.26))
	var sh_mat := Board3DAssets.make_unshaded_mat(_textures["soft_shadow"], Color(1, 1, 1, 0.85), 0)

	for sq in range(board.total_squares()):
		if not board.is_tile_valid(sq):
			continue
		var col: int = sq % board.width
		var row: int = sq / board.width
		var pos := Board3DAssets.grid_to_world(sq, board.width, board.height, 0.0)

		var tile := MeshInstance3D.new()
		tile.mesh = tile_mesh
		tile.material_override = mat_light if ((col + row) % 2 == 0) else mat_dark
		tile.position = pos
		_tiles_root.add_child(tile)

		var drop := MeshInstance3D.new()
		drop.mesh = sh_mesh
		drop.material_override = sh_mat
		drop.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
		drop.position = Vector3(pos.x, -Board3DAssets.TILE_TOP_Y - 0.008, pos.z + 0.05)
		_tiles_root.add_child(drop)


func _rebuild_pieces() -> void:
	_clear_node_children(_pieces_root)
	_enemy_nodes.clear()
	_active_node = null
	if board == null:
		return

	for sq in board.enemies.keys():
		var e_sq: int = int(sq)
		var e_type: int = int(board.enemies[sq])
		var row_y: int = e_sq / board.width
		var node := PieceNode.new()
		node.set_shadow_texture(_textures["piece_shadow"])
		node.setup(ChessConstants.make_piece(ChessConstants.BLACK, e_type), e_sq, row_y)
		node.position = Board3DAssets.grid_to_world(e_sq, board.width, board.height, Board3DAssets.TILE_TOP_Y)
		_pieces_root.add_child(node)
		_enemy_nodes[e_sq] = node

	if board.is_tile_valid(board.active_sq):
		var a_row: int = board.active_sq / board.width
		_active_node = PieceNode.new()
		_active_node.set_shadow_texture(_textures["piece_shadow"])
		_active_node.setup(ChessConstants.make_piece(ChessConstants.WHITE, board.active_type), board.active_sq, a_row)
		_active_node.position = Board3DAssets.grid_to_world(board.active_sq, board.width, board.height, Board3DAssets.TILE_TOP_Y)
		_pieces_root.add_child(_active_node)


func _add_overlay_quad(sq: int, q_size: Vector2, y_pos: float, tex: Texture2D, col: Color, priority: int) -> void:
	if board == null:
		return
	var mi := MeshInstance3D.new()
	mi.mesh = Board3DAssets.make_flat_quad_mesh(q_size)
	mi.material_override = Board3DAssets.make_unshaded_mat(tex, col, priority)
	mi.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	mi.position = Board3DAssets.grid_to_world(sq, board.width, board.height, y_pos)
	_overlays_root.add_child(mi)


func _refresh_hint_arrow() -> void:
	if _hint_arrow == null or _camera == null or board == null or _hint_stage < 2 or _hint_target_sq < 0:
		if _hint_arrow != null:
			_hint_arrow.clear_hint()
		return
	var vp_sz := Vector2(_viewport.size)
	if vp_sz.x <= 1.0 or vp_sz.y <= 1.0 or size.x <= 1.0 or size.y <= 1.0:
		return
	var from_w := Board3DAssets.grid_to_world(board.active_sq, board.width, board.height, Board3DAssets.TILE_TOP_Y + 0.04)
	var to_w := Board3DAssets.grid_to_world(_hint_target_sq, board.width, board.height, Board3DAssets.TILE_TOP_Y + 0.04)
	var sx := size.x / vp_sz.x
	var sy := size.y / vp_sz.y
	var from_2d: Vector2 = _camera.unproject_position(from_w) * Vector2(sx, sy)
	var to_2d: Vector2 = _camera.unproject_position(to_w) * Vector2(sx, sy)
	_hint_arrow.show_hint(from_2d, to_2d, clampf(size.x / float(board.width + 1), 64.0, 140.0))


func _clear_node_children(node: Node) -> void:
	if node == null:
		return
	for ch in node.get_children():
		ch.queue_free()
