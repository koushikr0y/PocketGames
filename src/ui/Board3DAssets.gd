class_name Board3DAssets
extends RefCounted

## Shared 3D board textures, bevelled tile materials, felt backdrops,
## ray-plane click picking, and portrait camera framing for Pocket King arcade boards.

const TILE_HEIGHT: float = 0.24
const TILE_TOP_Y: float = TILE_HEIGHT * 0.5


static func create_procedural_textures() -> Dictionary:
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

	return {
		"disc": ImageTexture.create_from_image(img_disc),
		"piece_shadow": ImageTexture.create_from_image(img_psh),
		"ring": ImageTexture.create_from_image(img_ring),
		"soft_shadow": ImageTexture.create_from_image(img_sh),
		"square_glow": ImageTexture.create_from_image(img_sq),
	}


static func create_tile_resources(
	light_top: Color = Color("f4e4bc"),
	light_side: Color = Color("b59b67"),
	dark_top: Color = Color("cca96c"),
	dark_side: Color = Color("8b6e3f")
) -> Dictionary:
	var tile_mesh := BoxMesh.new()
	tile_mesh.size = Vector3(1.0, TILE_HEIGHT, 1.0)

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
	var mat_light := ShaderMaterial.new()
	mat_light.shader = sh
	mat_light.set_shader_parameter("top_color", light_top)
	mat_light.set_shader_parameter("side_color", light_side)

	var mat_dark := ShaderMaterial.new()
	mat_dark.shader = sh
	mat_dark.set_shader_parameter("top_color", dark_top)
	mat_dark.set_shader_parameter("side_color", dark_side)

	return {
		"tile_mesh": tile_mesh,
		"mat_light": mat_light,
		"mat_dark": mat_dark,
	}


static func create_desaturate_material() -> ShaderMaterial:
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
	var mat := ShaderMaterial.new()
	mat.shader = vp_shader
	mat.set_shader_parameter("desaturate", 0.0)
	return mat


static func create_matte_felt_material(base_color: Color) -> ShaderMaterial:
	var bg_sh := Shader.new()
	bg_sh.code = """
shader_type canvas_item;
uniform vec4 base_color : source_color = vec4(0.30, 0.34, 0.48, 1.0);
uniform float desaturate : hint_range(0.0, 1.0) = 0.0;
void fragment() {
	float d = length((UV - vec2(0.5, 0.45)) * vec2(1.0, 0.85));
	float glow = exp(-d * d * 4.2) * 0.14;
	float edge_shade = smoothstep(0.38, 1.05, d) * 0.22;
	vec3 col = clamp(base_color.rgb * (1.0 - edge_shade) + vec3(glow), 0.0, 1.0);
	float lum = dot(col, vec3(0.299, 0.587, 0.114));
	COLOR = vec4(mix(col, vec3(lum * 0.82), desaturate), 1.0);
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = bg_sh
	mat.set_shader_parameter("base_color", base_color)
	mat.set_shader_parameter("desaturate", 0.0)
	return mat


static func setup_3d_viewport_bundle(parent: Control) -> Dictionary:
	var vp_container := SubViewportContainer.new()
	vp_container.set_anchors_preset(Control.PRESET_FULL_RECT)
	vp_container.stretch = true
	vp_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var vp_mat := create_desaturate_material()
	vp_container.material = vp_mat
	parent.add_child(vp_container)

	var viewport := SubViewport.new()
	viewport.transparent_bg = true
	viewport.own_world_3d = true
	viewport.msaa_3d = Viewport.MSAA_DISABLED if OS.has_feature("mobile") else Viewport.MSAA_4X
	vp_container.add_child(viewport)

	var world_root := Node3D.new()
	viewport.add_child(world_root)

	var world_env := WorldEnvironment.new()
	var env := Environment.new()
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.92, 0.92, 0.90)
	env.ambient_light_energy = 0.72
	world_env.environment = env
	world_root.add_child(world_env)

	var dir_light := DirectionalLight3D.new()
	dir_light.light_energy = 0.62
	dir_light.rotation_degrees = Vector3(-58.0, -25.0, 0.0)
	world_root.add_child(dir_light)

	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_PERSPECTIVE
	camera.fov = 21.0
	camera.near = 0.5
	camera.far = 120.0
	world_root.add_child(camera)

	var tiles_root := Node3D.new()
	world_root.add_child(tiles_root)

	var overlays_root := Node3D.new()
	world_root.add_child(overlays_root)

	var pieces_root := Node3D.new()
	world_root.add_child(pieces_root)

	return {
		"viewport_container": vp_container,
		"viewport_mat": vp_mat,
		"viewport": viewport,
		"world_root": world_root,
		"camera": camera,
		"tiles_root": tiles_root,
		"overlays_root": overlays_root,
		"pieces_root": pieces_root,
	}


static func grid_to_world(sq: int, width: int, height: int, y_pos: float = TILE_TOP_Y) -> Vector3:
	@warning_ignore("integer_division")
	var row: int = sq / width
	var col: int = sq % width
	var x: float = (float(col) - float(width - 1) * 0.5)
	var z: float = (float(row) - float(height - 1) * 0.5)
	return Vector3(x, y_pos, z)


static func frame_camera(
	camera: Camera3D,
	vp_size: Vector2,
	width: int,
	height: int,
	span_pad_x: float = 0.72,
	span_pad_z: float = 1.15
) -> Vector3:
	if camera == null or vp_size.x <= 10.0 or vp_size.y <= 10.0:
		return Vector3.ZERO
	var aspect: float = vp_size.x / vp_size.y
	var half_fov_v: float = deg_to_rad(camera.fov * 0.5)
	var tan_v: float = tan(half_fov_v)
	var tan_h: float = tan_v * aspect

	var span_x: float = float(width) + span_pad_x
	var span_z: float = float(height) + span_pad_z
	var dist_x: float = (span_x * 0.5) / maxf(0.01, tan_h)
	var dist_z: float = (span_z * 0.5) / maxf(0.01, tan_v)
	var cam_dist: float = maxf(dist_x, dist_z)

	var pitch_deg: float = 61.5
	var pitch_rad: float = deg_to_rad(pitch_deg)
	var cam_base_pos := Vector3(
		0.0,
		cam_dist * sin(pitch_rad),
		cam_dist * cos(pitch_rad) + 0.05
	)
	camera.position = cam_base_pos
	camera.look_at(Vector3(0.0, 0.0, -0.06), Vector3.UP)
	return cam_base_pos


static func pick_square_from_screen(
	camera: Camera3D,
	control_size: Vector2,
	vp_size: Vector2,
	screen_pos: Vector2,
	width: int,
	height: int
) -> int:
	if camera == null or control_size.x <= 1.0 or control_size.y <= 1.0:
		return -1
	var vp_pos := Vector2(
		screen_pos.x * vp_size.x / control_size.x,
		screen_pos.y * vp_size.y / control_size.y
	)
	var ray_origin: Vector3 = camera.project_ray_origin(vp_pos)
	var ray_dir: Vector3 = camera.project_ray_normal(vp_pos)
	if absf(ray_dir.y) < 0.0001:
		return -1
	var t: float = (TILE_TOP_Y - ray_origin.y) / ray_dir.y
	if t <= 0.0:
		return -1
	var hit: Vector3 = ray_origin + ray_dir * t
	var col: int = int(floor(hit.x + float(width) * 0.5))
	var row: int = int(floor(hit.z + float(height) * 0.5))
	if col < 0 or col >= width or row < 0 or row >= height:
		return -1
	return row * width + col


static func make_flat_quad_mesh(sz: Vector2) -> QuadMesh:
	var q := QuadMesh.new()
	q.size = sz
	return q


static func make_unshaded_mat(tex: Texture2D, col: Color, priority: int) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	if tex != null:
		mat.albedo_texture = tex
	mat.albedo_color = col
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.render_priority = priority
	return mat
