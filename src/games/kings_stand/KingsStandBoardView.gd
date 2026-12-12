@warning_ignore("integer_division")
class_name KingsStandBoardView
extends Control

## 3D 5x6 survival board renderer for King's Stand:
## subtle crimson threat highlights, green/gold legal step & Knight Leap dots,
## animated King captures, Sweep knockbacks, enemy advances, and Check shudders.

signal move_requested(dest_sq: int)

var board: KingsStandBoard = null
var input_enabled: bool = true

var _vp_container: SubViewportContainer
var _vp_mat: ShaderMaterial
var _grey_tween: Tween
var _viewport: SubViewport
var _camera: Camera3D
var _tiles_root: Node3D
var _overlays_root: Node3D
var _pieces_root: Node3D

var _textures: Dictionary = {}
var _tile_res: Dictionary = {}
var _king_node: PieceNode = null
var _enemy_nodes: Dictionary = {} # sq -> PieceNode

var _cam_base_pos: Vector3 = Vector3.ZERO
var _shake_time_left: float = 0.0
var _shake_duration: float = 0.0
var _shake_strength: float = 0.0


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
	_cam_base_pos = Board3DAssets.frame_camera(
		_camera, Vector2(_viewport.size), KingsStandBoard.WIDTH, KingsStandBoard.HEIGHT, 0.72, 1.05
	)


func set_board(p_board: KingsStandBoard) -> void:
	board = p_board
	set_greyscale(false)
	_rebuild_all()
	_on_resized()


func sync_from_board() -> void:
	_rebuild_pieces()
	refresh_overlays()


func refresh_overlays() -> void:
	_clear_node_children(_overlays_root)
	if board == null:
		return

	var threats := board.get_threat_map(-1, board.king_sq)
	for sq_var in threats.keys():
		var tsq: int = int(sq_var)
		if tsq == board.king_sq:
			continue
		_add_overlay_quad(
			tsq,
			Vector2(0.92, 0.92),
			Board3DAssets.TILE_TOP_Y + 0.002,
			_textures["square_glow"],
			Color(0.94, 0.14, 0.18, 0.44),
			1
		)

	# King square highlight (crimson warning if in Check, soft gold otherwise)
	var k_col := Color(0.98, 0.22, 0.22, 0.78) if board.in_check else Color(1.0, 0.85, 0.30, 0.56)
	_add_overlay_quad(
		board.king_sq,
		Vector2(0.94, 0.94),
		Board3DAssets.TILE_TOP_Y + 0.004,
		_textures["square_glow"],
		k_col,
		2
	)

	if board.game_over or not board.pending_boons.is_empty():
		return

	var enemy_sqs := {}
	for e in board.enemies:
		enemy_sqs[int(e["sq"])] = true

	var move_col := Color(1.0, 0.84, 0.22, 0.95) if board.leap_armed else Color(0.18, 0.86, 0.45, 0.92)
	for msq in board.get_legal_king_moves():
		if enemy_sqs.has(msq):
			_add_overlay_quad(
				msq,
				Vector2(0.92, 0.92),
				Board3DAssets.TILE_TOP_Y + 0.005,
				_textures["ring"],
				move_col,
				3
			)
		else:
			_add_overlay_quad(
				msq,
				Vector2(0.42, 0.42),
				Board3DAssets.TILE_TOP_Y + 0.005,
				_textures["disc"],
				move_col,
				3
			)


func play_turn_animation(res: Dictionary, on_done: Callable) -> void:
	if board == null or _king_node == null:
		sync_from_board()
		if on_done.is_valid():
			on_done.call()
		return

	var to_sq: int = int(res.get("to_sq", board.king_sq))
	var dst_world := Board3DAssets.grid_to_world(to_sq, KingsStandBoard.WIDTH, KingsStandBoard.HEIGHT, Board3DAssets.TILE_TOP_Y)
	var k_row: int = to_sq / KingsStandBoard.WIDTH

	var cam_b: Basis = _camera.global_transform.basis if _camera != null else Basis.IDENTITY
	var is_cap := _enemy_nodes.has(to_sq)
	if is_cap:
		var victim: PieceNode = _enemy_nodes[to_sq]
		_enemy_nodes.erase(to_sq)
		if is_instance_valid(victim):
			victim.play_captured_pop()

	_clear_node_children(_overlays_root)
	_king_node.set_row_priority(k_row)
	_king_node.move_to_world(dst_world, 0.19, 0.20, cam_b, is_cap)

	var step_tw := create_tween()
	step_tw.tween_interval(0.20)
	step_tw.tween_callback(func():
		# Push events (Royal Sweep)
		var pushed: Array = res.get("pushed", [])
		for p in pushed:
			var p_from: int = int(p["from_sq"])
			var p_to: int = int(p["to_sq"])
			if _enemy_nodes.has(p_from):
				var pnode: PieceNode = _enemy_nodes[p_from]
				_enemy_nodes.erase(p_from)
				_enemy_nodes[p_to] = pnode
				if is_instance_valid(pnode):
					pnode.set_row_priority(p_to / KingsStandBoard.WIDTH)
					pnode.move_to_world(
						Board3DAssets.grid_to_world(p_to, KingsStandBoard.WIDTH, KingsStandBoard.HEIGHT, Board3DAssets.TILE_TOP_Y),
						0.12, 0.08, cam_b, false
					)

		var emoves: Array = res.get("enemy_moves", [])
		if emoves.is_empty():
			_finish_turn_visuals(res, on_done)
			return

		for i in range(emoves.size()):
			var mv: Dictionary = emoves[i]
			var e_from: int = int(mv["from_sq"])
			var e_to: int = int(mv["to_sq"])
			if _enemy_nodes.has(e_from):
				var enode: PieceNode = _enemy_nodes[e_from]
				_enemy_nodes.erase(e_from)
				_enemy_nodes[e_to] = enode
				var dest_w := Board3DAssets.grid_to_world(e_to, KingsStandBoard.WIDTH, KingsStandBoard.HEIGHT, Board3DAssets.TILE_TOP_Y)
				if is_instance_valid(enode):
					enode.set_row_priority(e_to / KingsStandBoard.WIDTH)
					enode.move_to_world(dest_w, 0.16, 0.14, cam_b, false)

		var wait_tw := create_tween()
		wait_tw.tween_interval(0.19)
		wait_tw.tween_callback(func(): _finish_turn_visuals(res, on_done))
	)


func _finish_turn_visuals(res: Dictionary, on_done: Callable) -> void:
	sync_from_board()
	if bool(res.get("in_check", false)) and _king_node != null:
		_king_node.play_check_shudder()
		trigger_shake(0.05, 0.16)
	if bool(res.get("game_over", false)) and _king_node != null and _camera != null:
		_king_node.play_defeat_animation(_camera.global_transform.basis)
		set_greyscale(true)
	if on_done.is_valid():
		on_done.call()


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
			_camera, size, Vector2(_viewport.size), event.position,
			KingsStandBoard.WIDTH, KingsStandBoard.HEIGHT
		)
		if sq >= 0 and board.get_legal_king_moves().has(sq):
			move_requested.emit(sq)
			accept_event()


func _rebuild_all() -> void:
	_clear_node_children(_tiles_root)
	_rebuild_tiles()
	_rebuild_pieces()
	refresh_overlays()


func _rebuild_tiles() -> void:
	var tile_mesh: BoxMesh = _tile_res["tile_mesh"]
	var mat_light: ShaderMaterial = _tile_res["mat_light"]
	var mat_dark: ShaderMaterial = _tile_res["mat_dark"]
	var sh_mesh := Board3DAssets.make_flat_quad_mesh(Vector2(1.26, 1.26))
	var sh_mat := Board3DAssets.make_unshaded_mat(_textures["soft_shadow"], Color(1, 1, 1, 0.85), 0)

	for sq in range(KingsStandBoard.TOTAL_SQUARES):
		var col: int = sq % KingsStandBoard.WIDTH
		var row: int = sq / KingsStandBoard.WIDTH
		var pos := Board3DAssets.grid_to_world(sq, KingsStandBoard.WIDTH, KingsStandBoard.HEIGHT, 0.0)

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
	_king_node = null
	if board == null:
		return

	for e in board.enemies:
		var esq: int = int(e["sq"])
		var etype: int = int(e["type"])
		var enode := PieceNode.new()
		enode.set_shadow_texture(_textures["piece_shadow"])
		enode.setup(ChessConstants.make_piece(ChessConstants.BLACK, etype), esq, esq / KingsStandBoard.WIDTH)
		enode.position = Board3DAssets.grid_to_world(esq, KingsStandBoard.WIDTH, KingsStandBoard.HEIGHT, Board3DAssets.TILE_TOP_Y)
		_pieces_root.add_child(enode)
		_enemy_nodes[esq] = enode

	_king_node = PieceNode.new()
	_king_node.set_shadow_texture(_textures["piece_shadow"])
	_king_node.setup(ChessConstants.W_KING, board.king_sq, board.king_sq / KingsStandBoard.WIDTH)
	_king_node.position = Board3DAssets.grid_to_world(board.king_sq, KingsStandBoard.WIDTH, KingsStandBoard.HEIGHT, Board3DAssets.TILE_TOP_Y)
	_pieces_root.add_child(_king_node)


func _add_overlay_quad(sq: int, q_size: Vector2, y_pos: float, tex: Texture2D, col: Color, priority: int) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = Board3DAssets.make_flat_quad_mesh(q_size)
	mi.material_override = Board3DAssets.make_unshaded_mat(tex, col, priority)
	mi.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	mi.position = Board3DAssets.grid_to_world(sq, KingsStandBoard.WIDTH, KingsStandBoard.HEIGHT, y_pos)
	_overlays_root.add_child(mi)


func _clear_node_children(node: Node) -> void:
	if node == null:
		return
	for ch in node.get_children():
		ch.queue_free()
