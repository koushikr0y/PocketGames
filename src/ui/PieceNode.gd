class_name PieceNode
extends Node3D

## 3D chess piece holder: renders the glossy 2.5D piece sprite cleanly above the 3D tile
## with fixed proportions and smooth slide animations on moves.

var square: int = -1
var piece_code: int = ChessConstants.EMPTY

var _sprite: Sprite3D
var _shadow: MeshInstance3D
var _tween: Tween


func _init() -> void:
	_shadow = MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(0.88, 0.64)
	_shadow.mesh = quad
	_shadow.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	_shadow.position = Vector3(0.04, 0.004, 0.14)
	add_child(_shadow)

	_sprite = Sprite3D.new()
	_sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_sprite.transparent = true
	_sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_sprite.pixel_size = 0.0046
	# Canvas is 200x281 with piece bottom outline at ~y=273 (132.5px below center 140.5).
	# offset.y = 134.0 + slight Y elevation prevents bottom clipping while z=0.26 centers the base in the tile.
	_sprite.offset = Vector2(0.0, 134.0)
	_sprite.position = Vector3(0.0, 0.022, 0.26)
	add_child(_sprite)


func set_shadow_texture(tex: Texture2D) -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.albedo_color = Color(0.0, 0.0, 0.0, 0.34)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.render_priority = 3
	_shadow.material_override = mat


func setup(p_code: int, sq: int, row_y: int) -> void:
	piece_code = p_code
	square = sq
	var tex_path: String = ChessConstants.piece_texture_path(p_code)
	if tex_path != "" and ResourceLoader.exists(tex_path):
		_sprite.texture = load(tex_path)
	_sprite.render_priority = 4 + row_y * 2


func set_row_priority(row_y: int) -> void:
	_sprite.render_priority = 4 + row_y * 2


func move_to_world(target_pos: Vector3, duration: float = 0.16) -> void:
	if _tween and _tween.is_valid():
		_tween.kill()
	if duration <= 0.0:
		position = target_pos
		return
	_tween = create_tween()
	_tween.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_tween.tween_property(self, "position", target_pos, duration)
