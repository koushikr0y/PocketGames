@warning_ignore("integer_division")
class_name ArenaBoardView
extends Control

## 3D 8x8 Arena board renderer supporting White & flipped Black perspectives,
## legal dot/ring overlays, last-move trail, castling/en-passant, check/mate VFX, and PieceNode hops.

signal move_attempted(from_sq: int, to_sq: int)

const SIZE_N: int = 8

var state: ChessState = null
var player_color: int = ChessConstants.WHITE
var board_flipped: bool = false
var input_enabled: bool = true

var _vp_container: SubViewportContainer
var _vp_mat: ShaderMaterial
var _viewport: SubViewport
var _camera: Camera3D
var _tiles_root: Node3D
var _overlays_root: Node3D
var _pieces_root: Node3D

var _textures: Dictionary = {}
var _tile_res: Dictionary = {}
var _piece_nodes: Dictionary = {} # sq -> PieceNode
var _legal_moves: PackedInt32Array = PackedInt32Array()

var _selected_sq: int = -1
var _last_from_sq: int = -1
var _last_to_sq: int = -1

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
	_cam_base_pos = Board3DAssets.frame_camera(_camera, Vector2(_viewport.size), SIZE_N, SIZE_N, 0.72, 1.05)


func setup_match(p_state: ChessState, p_player_color: int) -> void:
	state = p_state
	player_color = p_player_color
	board_flipped = (p_player_color == ChessConstants.BLACK)
	_selected_sq = -1
	_last_from_sq = -1
	_last_to_sq = -1
	_clear_node_children(_tiles_root)
	_rebuild_tiles()
	sync_from_state(p_state)
	_on_resized()


func sync_from_state(p_state: ChessState) -> void:
	state = p_state
	_legal_moves = state.generate_legal_moves() if state != null else PackedInt32Array()
	_rebuild_pieces()
	refresh_overlays()


func get_legal_moves() -> PackedInt32Array:
	return _legal_moves


func _visual_row(sq: int) -> int:
	var r: int = sq / SIZE_N
	return (SIZE_N - 1 - r) if board_flipped else r


func _sq_to_world(sq: int, y_pos: float) -> Vector3:
	var c: int = sq % SIZE_N
	var r: int = sq / SIZE_N
	var vc: int = (SIZE_N - 1 - c) if board_flipped else c
	var vr: int = (SIZE_N - 1 - r) if board_flipped else r
	return Vector3(float(vc) - float(SIZE_N - 1) * 0.5, y_pos, float(vr) - float(SIZE_N - 1) * 0.5)


func play_visual_move(m: int, new_state: ChessState) -> void:
	var from_sq: int = ChessConstants.move_from(m)
	var to_sq: int = ChessConstants.move_to(m)
	var promo: int = ChessConstants.move_promo(m)
	var prev_state := state
	state = new_state
	_selected_sq = -1
	_last_from_sq = from_sq
	_last_to_sq = to_sq
	_legal_moves = state.generate_legal_moves()

	var is_capture: bool = _piece_nodes.has(to_sq)
	if is_capture:
		var cap_node: PieceNode = _piece_nodes[to_sq]
		_piece_nodes.erase(to_sq)
		if is_instance_valid(cap_node):
			cap_node.play_captured_pop()
		trigger_shake(0.03, 0.12)
	elif prev_state != null and (new_state.board[to_sq] & 7) == ChessConstants.TYPE_PAWN and (to_sq % SIZE_N) != (from_sq % SIZE_N):
		# En Passant pawn capture removes enemy pawn beside from_sq
		var ep_cap_sq: int = (from_sq / SIZE_N) * SIZE_N + (to_sq % SIZE_N)
		if _piece_nodes.has(ep_cap_sq):
			var ep_node: PieceNode = _piece_nodes[ep_cap_sq]
			_piece_nodes.erase(ep_cap_sq)
			if is_instance_valid(ep_node):
				ep_node.play_captured_pop()
			is_capture = true
			trigger_shake(0.03, 0.12)

	if _piece_nodes.has(from_sq):
		var pnode: PieceNode = _piece_nodes[from_sq]
		_piece_nodes.erase(from_sq)
		_piece_nodes[to_sq] = pnode
		var vrow: int = _visual_row(to_sq)
		pnode.square = to_sq
		pnode.set_row_priority(vrow)
		if promo != ChessConstants.TYPE_NONE:
			pnode.setup(state.board[to_sq], to_sq, vrow)
		var is_knight: bool = (state.board[to_sq] & 7) == ChessConstants.TYPE_KNIGHT
		var arc_h: float = 0.34 if is_knight else (0.26 if is_capture else 0.18)
		var cam_b: Basis = _camera.global_transform.basis if _camera != null and _camera.is_inside_tree() else Basis.IDENTITY
		pnode.move_to_world(_sq_to_world(to_sq, Board3DAssets.TILE_TOP_Y), 0.22, arc_h, cam_b, is_capture)

		# Castling: slide paired rook simultaneously
		if (new_state.board[to_sq] & 7) == ChessConstants.TYPE_KING and abs((to_sq % SIZE_N) - (from_sq % SIZE_N)) == 2:
			var r_from: int = -1
			var r_to: int = -1
			if to_sq == 62:
				r_from = 63; r_to = 61
			elif to_sq == 58:
				r_from = 56; r_to = 59
			elif to_sq == 6:
				r_from = 7; r_to = 5
			elif to_sq == 2:
				r_from = 0; r_to = 3
			if r_from >= 0 and _piece_nodes.has(r_from):
				var rnode: PieceNode = _piece_nodes[r_from]
				_piece_nodes.erase(r_from)
				_piece_nodes[r_to] = rnode
				var r_vrow: int = _visual_row(r_to)
				rnode.square = r_to
				rnode.set_row_priority(r_vrow)
				rnode.move_to_world(_sq_to_world(r_to, Board3DAssets.TILE_TOP_Y), 0.22, 0.16, cam_b, false)
	else:
		_rebuild_pieces()

	refresh_overlays()


func trigger_check_vfx(king_sq: int) -> void:
	if _piece_nodes.has(king_sq):
		var knode: PieceNode = _piece_nodes[king_sq]
		if is_instance_valid(knode):
			knode.play_check_shudder()
	trigger_shake(0.045, 0.15)


func play_checkmate_vfx(king_sq: int) -> void:
	trigger_shake(0.06, 0.22)
	if _piece_nodes.has(king_sq) and _camera != null:
		var knode: PieceNode = _piece_nodes[king_sq]
		if is_instance_valid(knode):
			knode.play_defeat_animation(_camera.global_transform.basis)


func trigger_shake(strength: float = 0.04, duration: float = 0.14) -> void:
	_shake_strength = strength
	_shake_duration = duration
	_shake_time_left = duration


func refresh_overlays() -> void:
	_clear_node_children(_overlays_root)
	if state == null:
		return

	for lsq in [_last_from_sq, _last_to_sq]:
		if lsq >= 0:
			_add_overlay_quad(lsq, Vector2(0.95, 0.95), Board3DAssets.TILE_TOP_Y + 0.002, _textures["square_glow"], Color(0.96, 0.86, 0.32, 0.34), 1)

	# Crimson ring on checked King
	if state.is_in_check(state.turn):
		var ksq: int = state.white_king_sq if state.turn == ChessConstants.WHITE else state.black_king_sq
		if ksq >= 0:
			_add_overlay_quad(ksq, Vector2(0.96, 0.96), Board3DAssets.TILE_TOP_Y + 0.004, _textures["square_glow"], Color(0.96, 0.18, 0.22, 0.72), 2)

	if _selected_sq >= 0:
		_add_overlay_quad(_selected_sq, Vector2(0.96, 0.96), Board3DAssets.TILE_TOP_Y + 0.005, _textures["square_glow"], Color(1.0, 0.84, 0.24, 0.84), 3)
		var sel_is_pawn: bool = (state.board[_selected_sq] & 7) == ChessConstants.TYPE_PAWN
		for m in _legal_moves:
			if ChessConstants.move_from(m) == _selected_sq:
				var tsq := ChessConstants.move_to(m)
				var is_cap_sq: bool = state.board[tsq] != ChessConstants.EMPTY or (state.standard_rules and sel_is_pawn and tsq == state.en_passant_sq and state.en_passant_sq >= 0)
				if is_cap_sq:
					_add_overlay_quad(tsq, Vector2(0.90, 0.90), Board3DAssets.TILE_TOP_Y + 0.006, _textures["ring"], Color(0.16, 0.85, 0.45, 0.92), 4)
				else:
					_add_overlay_quad(tsq, Vector2(0.36, 0.36), Board3DAssets.TILE_TOP_Y + 0.006, _textures["disc"], Color(0.14, 0.18, 0.22, 0.42), 4)


func _gui_input(event: InputEvent) -> void:
	if not input_enabled or state == null or state.turn != player_color:
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var vsq := Board3DAssets.pick_square_from_screen(
			_camera, size, Vector2(_viewport.size), event.position, SIZE_N, SIZE_N
		)
		if vsq < 0:
			_deselect()
			return
		var vc: int = vsq % SIZE_N
		var vr: int = vsq / SIZE_N
		var sq: int = ((SIZE_N - 1 - vr) * SIZE_N + (SIZE_N - 1 - vc)) if board_flipped else vsq

		if _selected_sq >= 0:
			for m in _legal_moves:
				if ChessConstants.move_from(m) == _selected_sq and ChessConstants.move_to(m) == sq:
					var from_sq := _selected_sq
					_deselect()
					move_attempted.emit(from_sq, sq)
					accept_event()
					return

		var p: int = state.board[sq]
		if p != ChessConstants.EMPTY and ChessConstants.piece_color(p) == player_color:
			if _selected_sq == sq:
				_deselect()
			else:
				_select(sq)
		else:
			_deselect()
		accept_event()


func _select(sq: int) -> void:
	if _selected_sq >= 0 and _piece_nodes.has(_selected_sq):
		_piece_nodes[_selected_sq].set_selected(false)
	_selected_sq = sq
	if _piece_nodes.has(sq):
		_piece_nodes[sq].set_selected(true)
	refresh_overlays()


func _deselect() -> void:
	if _selected_sq >= 0 and _piece_nodes.has(_selected_sq):
		_piece_nodes[_selected_sq].set_selected(false)
	_selected_sq = -1
	refresh_overlays()


func _rebuild_tiles() -> void:
	var tile_mesh: BoxMesh = _tile_res["tile_mesh"]
	var mat_light: ShaderMaterial = _tile_res["mat_light"]
	var mat_dark: ShaderMaterial = _tile_res["mat_dark"]
	var sh_mesh := Board3DAssets.make_flat_quad_mesh(Vector2(1.24, 1.24))
	var sh_mat := Board3DAssets.make_unshaded_mat(_textures["soft_shadow"], Color(1, 1, 1, 0.85), 0)

	for sq in range(SIZE_N * SIZE_N):
		var c: int = sq % SIZE_N
		var r: int = sq / SIZE_N
		var pos := _sq_to_world(sq, 0.0)
		var tile := MeshInstance3D.new()
		tile.mesh = tile_mesh
		tile.material_override = mat_light if ((c + r) % 2 == 0) else mat_dark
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
	_piece_nodes.clear()
	if state == null:
		return
	for sq in range(SIZE_N * SIZE_N):
		var p: int = state.board[sq]
		if p == ChessConstants.EMPTY:
			continue
		var vrow := _visual_row(sq)
		var pnode := PieceNode.new()
		pnode.set_shadow_texture(_textures["piece_shadow"])
		pnode.setup(p, sq, vrow)
		pnode.position = _sq_to_world(sq, Board3DAssets.TILE_TOP_Y)
		_pieces_root.add_child(pnode)
		_piece_nodes[sq] = pnode


func _add_overlay_quad(sq: int, q_size: Vector2, y_pos: float, tex: Texture2D, col: Color, priority: int) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = Board3DAssets.make_flat_quad_mesh(q_size)
	mi.material_override = Board3DAssets.make_unshaded_mat(tex, col, priority)
	mi.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	mi.position = _sq_to_world(sq, y_pos)
	_overlays_root.add_child(mi)


func _clear_node_children(node: Node) -> void:
	if node == null:
		return
	for ch in node.get_children():
		ch.queue_free()
