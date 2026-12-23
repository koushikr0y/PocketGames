extends Control

## Pocket King Main Menu (Hub): aligned 1:1 with main_menu_v4_draft.html.
## Features per-launch tabletop palette rotation, top-left Plush King mascot coin,
## warm 3D ivory/maple Royal Mate hero card with rounded mini-board & Play CTA,
## and 2x2 frosted glass More Games Soon cards.

const MASCOT_TEX := "res://assets/android_icon_fg_432.png"
const FONT_BLACK_PATH := "res://assets/fonts/Outfit-Black.ttf"
const FONT_BOLD_PATH := "res://assets/fonts/Outfit-Bold.ttf"
const FONT_MED_PATH := "res://assets/fonts/Outfit-Medium.ttf"

var _font_black: Font
var _font_bold: Font
var _font_medium: Font

var _root_margin: MarginContainer
var _sfx: SoundFX
var _cloud_btn: CircleIconButton
var _sound_btn: CircleIconButton
var _cloud_popup: CloudSavePopup

var _top_bar: Control
var _mascot_btn: Button
var _title_box: Control
var _hero_wrap: Control
var _hero_lv_lbl: Label
var _hero_play_lbl: Label
var _arena_banner: Control
var _play_holder: Control
var _play_btn: Button
var _more_wrap: Control
var _cm_sub_lbl: Label
var _kt_sub_lbl: Label
var _mc_sub_lbl: Label
var _ks_sub_lbl: Label
var _footer_pill: Control

var _float_queen: TextureRect
var _float_king: TextureRect
var _float_queen_base_y: float = 0.0
var _float_king_base_y: float = 0.0
var _duel_wk: TextureRect
var _duel_bk: TextureRect
var _live_dot: Panel
var _float_time: float = 0.0

var _toast_panel: PanelContainer
var _toast_lbl: Label
var _hero_pulse_tween: Tween
var _toast_tween: Tween
var _transitioning: bool = false
var _mm_overlay: ArenaMatchmakingOverlay


class PlayTriangleIcon extends Control:
	func _init() -> void:
		custom_minimum_size = Vector2(26, 28)
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var w := size.x
		var h := size.y
		var pts := PackedVector2Array([
			Vector2(w * 0.16, h * 0.10),
			Vector2(w * 0.92, h * 0.50),
			Vector2(w * 0.16, h * 0.90),
		])
		draw_colored_polygon(pts, Color.WHITE)


func _ready() -> void:
	_init_fonts()
	_build_ui()
	_refresh_cloud_badge()
	SaveManager.progression_changed.connect(_refresh_progression_labels)
	SaveManager.cloud_status_changed.connect(_on_cloud_status_changed)
	resized.connect(_apply_safe_area_margins)
	call_deferred("_apply_safe_area_margins")
	call_deferred("_play_entrance_animation")

	var lm := get_node_or_null("/root/LevelManager")
	if lm != null and lm.has_method("prefetch_from"):
		lm.call("prefetch_from", SaveManager.current_level)

	SaveManager.call_deferred("check_play_store_updates_once")


func _init_fonts() -> void:
	if ResourceLoader.exists(FONT_BLACK_PATH):
		_font_black = load(FONT_BLACK_PATH)
	if ResourceLoader.exists(FONT_BOLD_PATH):
		_font_bold = load(FONT_BOLD_PATH)
	if ResourceLoader.exists(FONT_MED_PATH):
		_font_medium = load(FONT_MED_PATH)


func _apply_font(ctrl: Control, f: Font) -> void:
	if ctrl != null and f != null:
		ctrl.add_theme_font_override("font", f)


func _process(delta: float) -> void:
	_float_time += delta
	if _float_queen != null:
		_float_queen.position.y = _float_queen_base_y + sin(_float_time * 1.9) * 7.0
	if _float_king != null:
		_float_king.position.y = _float_king_base_y + sin(_float_time * 1.65 + 1.8) * 6.5
	if _duel_wk != null:
		_duel_wk.position.y = 16.0 + sin(_float_time * 2.2) * 3.5
	if _duel_bk != null:
		_duel_bk.position.y = 16.0 + sin(_float_time * 2.2 + 2.4) * 3.5
	if _live_dot != null:
		_live_dot.modulate.a = 0.55 + 0.45 * sin(_float_time * 4.5)


func _build_ui() -> void:
	_sfx = SoundFX.new()
	add_child(_sfx)
	_sfx.set_sound_enabled(SaveManager.sound_enabled)

	# --- 1. VIBRANT TABLETOP GRADIENT BACKDROP (Rotates every fresh app open) ---
	var theme_idx: int = SaveManager.get_session_menu_theme_index()
	var base_col: Color = ChessConstants.THEME_COLORS[theme_idx]

	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg_shader := Shader.new()
	bg_shader.code = """
shader_type canvas_item;
uniform vec4 base_color : source_color = vec4(0.224, 0.420, 0.549, 1.0);
void fragment() {
	float d = length((UV - vec2(0.5, 0.30)) * vec2(1.0, 0.85));
	float glow = exp(-d * d * 4.2) * 0.14;
	float edge_shade = smoothstep(0.36, 1.05, d) * 0.22;
	vec3 col = base_color.rgb * (1.0 - edge_shade) + vec3(glow);
	COLOR = vec4(clamp(col, 0.0, 1.0), 1.0);
}
"""
	var bg_mat := ShaderMaterial.new()
	bg_mat.shader = bg_shader
	bg_mat.set_shader_parameter("base_color", base_col)
	bg.material = bg_mat
	add_child(bg)

	# --- 2. SAFE-AREA MAIN LAYOUT ---
	_root_margin = MarginContainer.new()
	_root_margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root_margin.add_theme_constant_override("margin_left", 36)
	_root_margin.add_theme_constant_override("margin_right", 36)
	_root_margin.add_theme_constant_override("margin_top", 72)
	_root_margin.add_theme_constant_override("margin_bottom", 48)
	add_child(_root_margin)

	var main_vbox := VBoxContainer.new()
	main_vbox.add_theme_constant_override("separation", 18)
	_root_margin.add_child(main_vbox)

	# --- TOP BAR (White Plush Mascot Coin top-left, Sound top-right) ---
	_top_bar = _build_top_bar(base_col)
	main_vbox.add_child(_top_bar)

	# Balanced upper spacer matching tall & standard phone screens
	var top_sp := Control.new()
	top_sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	top_sp.size_flags_stretch_ratio = 0.24
	top_sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	main_vbox.add_child(top_sp)

	# --- CENTERED APPLICATION BRAND HEADER ---
	_title_box = _build_brand_header()
	main_vbox.add_child(_title_box)

	# --- FEATURED HERO CARD: ROYAL MATE ---
	_hero_wrap = _build_hero_card()
	main_vbox.add_child(_hero_wrap)

	# --- LIVE ARENA MULTIPLAYER BANNER ---
	_arena_banner = _build_arena_banner()
	main_vbox.add_child(_arena_banner)

	# --- ARCADE COLLECTION (2x2 Frosted Grid) ---
	_more_wrap = _build_more_games_section()
	main_vbox.add_child(_more_wrap)

	# Lower balance spacer
	var bot_sp := Control.new()
	bot_sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	bot_sp.size_flags_stretch_ratio = 0.34
	bot_sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	main_vbox.add_child(bot_sp)

	# --- BOTTOM STATUS PILL ---
	_footer_pill = _build_footer_pill()
	main_vbox.add_child(_footer_pill)

	# --- TOAST ---
	_build_toast()

	# --- IN-PLACE 1v1 ROULETTE MATCHMAKING OVERLAY ---
	_mm_overlay = ArenaMatchmakingOverlay.new()
	_mm_overlay.match_ready.connect(_on_arena_match_ready)
	add_child(_mm_overlay)

	# --- CLOUD SAVE MODAL ---
	_cloud_popup = CloudSavePopup.new()
	add_child(_cloud_popup)


func _build_top_bar(theme_col: Color) -> Control:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER

	# Top-left Plush King Mascot White Coin (flat MUST be false so StyleBoxFlat renders!)
	_mascot_btn = Button.new()
	_mascot_btn.flat = false
	_mascot_btn.focus_mode = Control.FOCUS_NONE
	_mascot_btn.custom_minimum_size = Vector2(124, 124)

	var coin_sb := StyleBoxFlat.new()
	coin_sb.bg_color = Color(0.99, 0.99, 0.99, 1.0)
	coin_sb.set_corner_radius_all(62)
	coin_sb.shadow_color = Color(0.0, 0.0, 0.0, 0.22)
	coin_sb.shadow_size = 2
	coin_sb.shadow_offset = Vector2(0, 8)
	_mascot_btn.add_theme_stylebox_override("normal", coin_sb)

	var coin_h := coin_sb.duplicate()
	coin_h.bg_color = Color(0.94, 0.96, 0.99, 1.0)
	_mascot_btn.add_theme_stylebox_override("hover", coin_h)
	_mascot_btn.add_theme_stylebox_override("pressed", coin_h)

	var tint_ring := Panel.new()
	tint_ring.set_anchors_preset(Control.PRESET_FULL_RECT)
	tint_ring.offset_left = 11
	tint_ring.offset_top = 11
	tint_ring.offset_right = -11
	tint_ring.offset_bottom = -11
	tint_ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tsb := StyleBoxFlat.new()
	# Opaque light pastel tint (alpha=1.0 so CLIP_CHILDREN_AND_DRAW keeps mascot vivid!)
	tsb.bg_color = Color.WHITE.lerp(theme_col, 0.14)
	tsb.set_corner_radius_all(52)
	tint_ring.add_theme_stylebox_override("panel", tsb)
	_mascot_btn.add_child(tint_ring)

	var mascot_tr := TextureRect.new()
	mascot_tr.set_anchors_preset(Control.PRESET_FULL_RECT)
	mascot_tr.offset_left = -10
	mascot_tr.offset_top = -12
	mascot_tr.offset_right = 10
	mascot_tr.offset_bottom = 8
	mascot_tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	mascot_tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	mascot_tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if ResourceLoader.exists(MASCOT_TEX):
		mascot_tr.texture = load(MASCOT_TEX)
	tint_ring.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
	tint_ring.add_child(mascot_tr)

	_mascot_btn.resized.connect(func(): _mascot_btn.pivot_offset = _mascot_btn.size * 0.5)
	_mascot_btn.pressed.connect(_on_mascot_tapped)
	row.add_child(_mascot_btn)

	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(sp)

	# Top-right white circular Cloud Save & Sound buttons
	var right_pills := HBoxContainer.new()
	right_pills.add_theme_constant_override("separation", 18)
	row.add_child(right_pills)

	_cloud_btn = CircleIconButton.new()
	_cloud_btn.custom_minimum_size = Vector2(114, 114)
	_cloud_btn.icon_kind = CircleIconButton.IconKind.CLOUD
	_cloud_btn.circle_mode = true
	_cloud_btn.pressed.connect(_open_cloud_save)
	right_pills.add_child(_cloud_btn)

	_sound_btn = CircleIconButton.new()
	_sound_btn.custom_minimum_size = Vector2(114, 114)
	_sound_btn.icon_kind = CircleIconButton.IconKind.SOUND_ON if SaveManager.sound_enabled else CircleIconButton.IconKind.SOUND_OFF
	_sound_btn.circle_mode = true
	_sound_btn.pressed.connect(_toggle_sound)
	right_pills.add_child(_sound_btn)

	return row


func _build_brand_header() -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)

	var title := Label.new()
	title.text = "Pocket King"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 84)
	title.add_theme_color_override("font_color", Color.WHITE)
	title.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.25))
	title.add_theme_constant_override("shadow_offset_y", 6)
	_apply_font(title, _font_black)
	box.add_child(title)

	var sub := Label.new()
	sub.text = "Mini Tabletop Game Collection"
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_font_size_override("font_size", 30)
	sub.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0, 0.80))
	_apply_font(sub, _font_medium)
	box.add_child(sub)

	return box


func _build_hero_card() -> Control:
	# 3D Maple Lip Container automatically sizes cleanly around the cream card
	var wrapper := PanelContainer.new()
	var lip_sb := StyleBoxFlat.new()
	lip_sb.bg_color = Color("b89861")
	lip_sb.set_corner_radius_all(44)
	lip_sb.content_margin_bottom = 18
	lip_sb.shadow_color = Color(0.0, 0.0, 0.0, 0.34)
	lip_sb.shadow_size = 24
	lip_sb.shadow_offset = Vector2(0, 14)
	wrapper.add_theme_stylebox_override("panel", lip_sb)

	var card := PanelContainer.new()
	card.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("faf1dc")
	sb.set_corner_radius_all(42)
	sb.content_margin_left = 36
	sb.content_margin_right = 36
	sb.content_margin_top = 28
	sb.content_margin_bottom = 28
	card.add_theme_stylebox_override("panel", sb)
	wrapper.add_child(card)

	# Warm ivory vertical gradient (#faf1dc -> #f1e1bc) clipped cleanly inside card
	var grad_tex := GradientTexture2D.new()
	grad_tex.fill_from = Vector2(0.5, 0.0)
	grad_tex.fill_to = Vector2(0.5, 1.0)
	var grad := Gradient.new()
	grad.set_color(0, Color("faf1dc"))
	grad.set_color(1, Color("f0dfba"))
	grad_tex.gradient = grad

	var grad_rect := TextureRect.new()
	grad_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	grad_rect.texture = grad_tex
	grad_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	grad_rect.stretch_mode = TextureRect.STRETCH_SCALE
	grad_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(grad_rect)

	# Diagonal glossy sheen shader
	var sheen := ColorRect.new()
	sheen.set_anchors_preset(Control.PRESET_FULL_RECT)
	sheen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sheen_sh := Shader.new()
	sheen_sh.code = """
shader_type canvas_item;
void fragment() {
	float cycle = mod(TIME * 0.44, 3.8);
	float band = (UV.x * 0.72 + UV.y * 0.28) - (cycle - 0.5);
	float glint = exp(-band * band * 95.0) * step(cycle, 1.8);
	COLOR = vec4(1.0, 1.0, 1.0, glint * 0.28);
}
"""
	var sheen_mat := ShaderMaterial.new()
	sheen_mat.shader = sheen_sh
	sheen.material = sheen_mat
	card.add_child(sheen)

	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 22)
	card.add_child(outer)

	var top_info := HBoxContainer.new()
	top_info.add_theme_constant_override("separation", 20)
	top_info.alignment = BoxContainer.ALIGNMENT_CENTER
	outer.add_child(top_info)

	# Left Title & Level Pill
	var text_col := VBoxContainer.new()
	text_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_col.add_theme_constant_override("separation", 8)
	top_info.add_child(text_col)

	var spec := PuzzleGenerator.get_level_spec(SaveManager.current_level)
	var badge_wrap := HBoxContainer.new()
	text_col.add_child(badge_wrap)

	var lv_pill := PanelContainer.new()
	var lsb := StyleBoxFlat.new()
	lsb.bg_color = Color(0.545, 0.431, 0.247, 0.16)
	lsb.set_corner_radius_all(18)
	lsb.content_margin_left = 20
	lsb.content_margin_right = 20
	lsb.content_margin_top = 8
	lsb.content_margin_bottom = 8
	lv_pill.add_theme_stylebox_override("panel", lsb)
	badge_wrap.add_child(lv_pill)

	var lv_lbl := Label.new()
	lv_lbl.text = "LEVEL %d  •  MATE IN %d" % [SaveManager.current_level, int(spec.mate_in)]
	lv_lbl.add_theme_font_size_override("font_size", 25)
	lv_lbl.add_theme_color_override("font_color", Color("6e5226"))
	_apply_font(lv_lbl, _font_bold)
	lv_pill.add_child(lv_lbl)
	_hero_lv_lbl = lv_lbl

	var game_lbl := Label.new()
	game_lbl.text = "Royal Mate"
	game_lbl.add_theme_font_size_override("font_size", 64)
	game_lbl.add_theme_color_override("font_color", Color("232933"))
	_apply_font(game_lbl, _font_black)
	text_col.add_child(game_lbl)

	var sub_lbl := Label.new()
	sub_lbl.text = "Checkmate in exact moves"
	sub_lbl.add_theme_font_size_override("font_size", 28)
	sub_lbl.add_theme_color_override("font_color", Color("5f523a"))
	_apply_font(sub_lbl, _font_medium)
	text_col.add_child(sub_lbl)

	# Right 3D Mini Checkerboard Vignette with shader-clipped 2x2 squares + overlapping pieces
	var board_holder := Control.new()
	board_holder.custom_minimum_size = Vector2(236, 218)
	board_holder.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	board_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_info.add_child(board_holder)

	var board_lip := PanelContainer.new()
	board_lip.set_anchors_preset(Control.PRESET_FULL_RECT)
	board_lip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bl_sb := StyleBoxFlat.new()
	bl_sb.bg_color = Color("8b6e3f")
	bl_sb.set_corner_radius_all(30)
	bl_sb.content_margin_bottom = 10
	board_lip.add_theme_stylebox_override("panel", bl_sb)
	board_holder.add_child(board_lip)

	var board_bezel := PanelContainer.new()
	board_bezel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bz_sb := StyleBoxFlat.new()
	bz_sb.bg_color = Color("b59b67")
	bz_sb.border_color = Color(1.0, 1.0, 1.0, 0.36)
	bz_sb.border_width_top = 2
	bz_sb.set_corner_radius_all(28)
	bz_sb.set_content_margin_all(12)
	board_bezel.add_theme_stylebox_override("panel", bz_sb)
	board_lip.add_child(board_bezel)

	# Crisp shader-rendered 2x2 checkerboard with rounded corners
	var checker_rect := ColorRect.new()
	checker_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var chk_sh := Shader.new()
	chk_sh.code = """
shader_type canvas_item;
uniform vec4 light_col : source_color = vec4(0.957, 0.894, 0.737, 1.0);
uniform vec4 dark_col : source_color = vec4(0.800, 0.663, 0.424, 1.0);
void fragment() {
	vec2 cell = floor(UV * 2.0);
	float is_dark = mod(cell.x + cell.y, 2.0);
	vec3 col = mix(light_col.rgb, dark_col.rgb, is_dark);
	vec2 p = abs(UV - vec2(0.5)) - vec2(0.5 - 0.14);
	float d = length(max(p, 0.0)) + min(max(p.x, p.y), 0.0) - 0.14;
	float alpha = 1.0 - smoothstep(-0.012, 0.008, d);
	COLOR = vec4(col, alpha);
}
"""
	var chk_mat := ShaderMaterial.new()
	chk_mat.shader = chk_sh
	checker_rect.material = chk_mat
	board_bezel.add_child(checker_rect)

	# Floating chess pieces layered ABOVE the clipped board
	_float_king = TextureRect.new()
	_float_king.size = Vector2(106, 118)
	_float_king.position = Vector2(114, -22)
	_float_king_base_y = _float_king.position.y
	_float_king.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_float_king.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_float_king.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bk_path := ChessConstants.piece_texture_path(ChessConstants.B_KING)
	if ResourceLoader.exists(bk_path):
		_float_king.texture = load(bk_path)
	board_holder.add_child(_float_king)

	_float_queen = TextureRect.new()
	_float_queen.size = Vector2(106, 118)
	_float_queen.position = Vector2(16, 68)
	_float_queen_base_y = _float_queen.position.y
	_float_queen.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_float_queen.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_float_queen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var wq_path := ChessConstants.piece_texture_path(ChessConstants.W_QUEEN)
	if ResourceLoader.exists(wq_path):
		_float_queen.texture = load(wq_path)
	board_holder.add_child(_float_queen)

	# Full-Width Chunky Dark Play CTA Button with unified 3D shadow lip
	_play_holder = Control.new()
	_play_holder.custom_minimum_size = Vector2(0, 114)
	_play_holder.resized.connect(func(): _play_holder.pivot_offset = _play_holder.size * 0.5)

	var play_lip := Panel.new()
	play_lip.set_anchors_preset(Control.PRESET_FULL_RECT)
	play_lip.offset_top = 10
	play_lip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var pl_sb := StyleBoxFlat.new()
	pl_sb.bg_color = Color("11151b")
	pl_sb.set_corner_radius_all(30)
	play_lip.add_theme_stylebox_override("panel", pl_sb)
	_play_holder.add_child(play_lip)

	_play_btn = Button.new()
	_play_btn.set_anchors_preset(Control.PRESET_FULL_RECT)
	_play_btn.offset_bottom = -10
	_play_btn.focus_mode = Control.FOCUS_NONE
	_play_btn.text = ""

	var p_norm := StyleBoxFlat.new()
	p_norm.bg_color = Color("242b35")
	p_norm.set_corner_radius_all(30)
	_play_btn.add_theme_stylebox_override("normal", p_norm)

	var p_hover := p_norm.duplicate()
	p_hover.bg_color = Color("2e3744")
	_play_btn.add_theme_stylebox_override("hover", p_hover)

	var p_press := p_norm.duplicate()
	p_press.bg_color = Color("1b2129")
	_play_btn.add_theme_stylebox_override("pressed", p_press)

	var play_content := CenterContainer.new()
	play_content.set_anchors_preset(Control.PRESET_FULL_RECT)
	play_content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_play_btn.add_child(play_content)

	var play_hbox := HBoxContainer.new()
	play_hbox.add_theme_constant_override("separation", 18)
	play_hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	play_hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	play_content.add_child(play_hbox)

	play_hbox.add_child(PlayTriangleIcon.new())

	var play_lbl := Label.new()
	play_lbl.text = "PLAY LEVEL %d" % SaveManager.current_level
	play_lbl.add_theme_font_size_override("font_size", 36)
	play_lbl.add_theme_color_override("font_color", Color.WHITE)
	_apply_font(play_lbl, _font_bold)
	play_hbox.add_child(play_lbl)
	_hero_play_lbl = play_lbl

	_play_btn.resized.connect(func(): _play_btn.pivot_offset = _play_btn.size * 0.5)
	_play_btn.button_down.connect(func():
		Haptics.tap()
		if _hero_pulse_tween and _hero_pulse_tween.is_valid():
			_hero_pulse_tween.kill()
		_play_holder.pivot_offset = _play_holder.size * 0.5
		var tw := create_tween()
		tw.tween_property(_play_btn, "position:y", 6.0, 0.06)
		tw.parallel().tween_property(_play_holder, "scale", Vector2(0.97, 0.97), 0.06)
	)
	_play_btn.button_up.connect(func():
		var tw := create_tween()
		tw.tween_property(_play_btn, "position:y", 0.0, 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(_play_holder, "scale", Vector2.ONE, 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	)
	_play_btn.pressed.connect(_on_play_royal_mate)
	_play_holder.add_child(_play_btn)
	outer.add_child(_play_holder)

	return wrapper


func _build_arena_banner() -> Control:
	var wrap := VBoxContainer.new()
	wrap.add_theme_constant_override("separation", 12)

	var hdr_row := HBoxContainer.new()
	hdr_row.add_theme_constant_override("separation", 16)
	hdr_row.alignment = BoxContainer.ALIGNMENT_CENTER
	wrap.add_child(hdr_row)

	var hdr_lbl := Label.new()
	hdr_lbl.text = "MULTIPLAYER ARENA"
	hdr_lbl.add_theme_font_size_override("font_size", 25)
	hdr_lbl.add_theme_color_override("font_color", Color("ffe074"))
	_apply_font(hdr_lbl, _font_bold)
	hdr_row.add_child(hdr_lbl)

	var hdr_line := ColorRect.new()
	hdr_line.custom_minimum_size = Vector2(0, 3)
	hdr_line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr_line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hdr_line.color = Color(1.0, 0.88, 0.45, 0.28)
	hdr_row.add_child(hdr_line)

	# Obsidian-Gold 3D Battle Slab with physical lip & sink press feedback
	var btn := Button.new()
	btn.focus_mode = Control.FOCUS_NONE
	btn.custom_minimum_size = Vector2(0, 174)
	var empty_sb := StyleBoxEmpty.new()
	btn.add_theme_stylebox_override("normal", empty_sb)
	btn.add_theme_stylebox_override("hover", empty_sb)
	btn.add_theme_stylebox_override("pressed", empty_sb)
	wrap.add_child(btn)

	var lip := Panel.new()
	lip.set_anchors_preset(Control.PRESET_FULL_RECT)
	lip.offset_top = 10
	lip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var lsb := StyleBoxFlat.new()
	lsb.bg_color = TabletopUITheme.OBSIDIAN_LIP
	lsb.set_corner_radius_all(34)
	lsb.shadow_color = Color(0.0, 0.0, 0.0, 0.34)
	lsb.shadow_size = 20
	lsb.shadow_offset = Vector2(0, 8)
	lip.add_theme_stylebox_override("panel", lsb)
	btn.add_child(lip)

	var face := Panel.new()
	face.set_anchors_preset(Control.PRESET_FULL_RECT)
	face.offset_bottom = -10
	face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fsb := StyleBoxFlat.new()
	fsb.bg_color = TabletopUITheme.OBSIDIAN_FACE
	fsb.border_color = TabletopUITheme.GOLD_RIM
	fsb.set_border_width_all(3)
	fsb.set_corner_radius_all(32)
	face.add_theme_stylebox_override("panel", fsb)
	btn.add_child(face)

	var row := HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 24
	row.offset_right = -24
	row.add_theme_constant_override("separation", 20)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	face.add_child(row)

	# Dual King Clash Crest framed inside a beveled mini Cream-Maple tile
	var crest_lip := PanelContainer.new()
	crest_lip.custom_minimum_size = Vector2(106, 108)
	crest_lip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	crest_lip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var clsb := StyleBoxFlat.new()
	clsb.bg_color = TabletopUITheme.CREAM_LIP
	clsb.set_corner_radius_all(26)
	clsb.content_margin_bottom = 6
	crest_lip.add_theme_stylebox_override("panel", clsb)
	row.add_child(crest_lip)

	var crest := PanelContainer.new()
	crest.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var csb := StyleBoxFlat.new()
	csb.bg_color = TabletopUITheme.CREAM_FACE
	csb.border_color = Color(1.0, 1.0, 1.0, 0.55)
	csb.set_border_width_all(2)
	csb.set_corner_radius_all(24)
	crest.add_theme_stylebox_override("panel", csb)
	crest_lip.add_child(crest)

	var crest_ctrl := Control.new()
	crest_ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	crest.add_child(crest_ctrl)

	var wk_tr := TextureRect.new()
	wk_tr.size = Vector2(62, 62)
	wk_tr.position = Vector2(4, 16)
	wk_tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	wk_tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	wk_tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var wk_p := ChessConstants.piece_texture_path(ChessConstants.W_KING)
	if ResourceLoader.exists(wk_p):
		wk_tr.texture = load(wk_p)
	crest_ctrl.add_child(wk_tr)
	_duel_wk = wk_tr

	var bk_tr := TextureRect.new()
	bk_tr.size = Vector2(62, 62)
	bk_tr.position = Vector2(34, 16)
	bk_tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bk_tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	bk_tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bk_p := ChessConstants.piece_texture_path(ChessConstants.B_KING)
	if ResourceLoader.exists(bk_p):
		bk_tr.texture = load(bk_p)
	crest_ctrl.add_child(bk_tr)
	_duel_bk = bk_tr

	var txt_col := VBoxContainer.new()
	txt_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	txt_col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	txt_col.add_theme_constant_override("separation", 3)
	txt_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(txt_col)

	var live_row := HBoxContainer.new()
	live_row.add_theme_constant_override("separation", 8)
	live_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	txt_col.add_child(live_row)

	var live_dot := Panel.new()
	live_dot.custom_minimum_size = Vector2(12, 12)
	live_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	live_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ldsb := StyleBoxFlat.new()
	ldsb.bg_color = Color("34d399")
	ldsb.set_corner_radius_all(6)
	live_dot.add_theme_stylebox_override("panel", ldsb)
	live_row.add_child(live_dot)
	_live_dot = live_dot

	var live_lbl := Label.new()
	live_lbl.text = "LIVE • 10 MIN RAPID"
	live_lbl.add_theme_font_size_override("font_size", 20)
	live_lbl.add_theme_color_override("font_color", Color("6ee7b7"))
	_apply_font(live_lbl, _font_bold)
	live_row.add_child(live_lbl)

	var t_lbl := Label.new()
	t_lbl.text = "1v1 Quick Chess"
	t_lbl.add_theme_font_size_override("font_size", 38)
	t_lbl.add_theme_color_override("font_color", Color.WHITE)
	_apply_font(t_lbl, _font_black)
	txt_col.add_child(t_lbl)

	var s_lbl := Label.new()
	s_lbl.text = "Instant matchmaking"
	s_lbl.add_theme_font_size_override("font_size", 22)
	s_lbl.add_theme_color_override("font_color", TabletopUITheme.TEXT_LIGHT_SUB)
	_apply_font(s_lbl, _font_medium)
	txt_col.add_child(s_lbl)

	# Chunky 3D Gold CTA Pill
	var cta_lip := PanelContainer.new()
	cta_lip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	cta_lip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var cpl := StyleBoxFlat.new()
	cpl.bg_color = TabletopUITheme.GOLD_LIP
	cpl.set_corner_radius_all(20)
	cpl.content_margin_bottom = 6
	cta_lip.add_theme_stylebox_override("panel", cpl)
	row.add_child(cta_lip)

	var cta_pill := PanelContainer.new()
	cta_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var psb := StyleBoxFlat.new()
	psb.bg_color = TabletopUITheme.GOLD_ACCENT
	psb.border_color = Color(1.0, 1.0, 1.0, 0.45)
	psb.set_border_width_all(2)
	psb.set_corner_radius_all(18)
	psb.content_margin_left = 22
	psb.content_margin_right = 22
	psb.content_margin_top = 11
	psb.content_margin_bottom = 11
	cta_pill.add_theme_stylebox_override("panel", psb)
	cta_lip.add_child(cta_pill)

	var plbl := Label.new()
	plbl.text = "PLAY 1v1"
	plbl.add_theme_font_size_override("font_size", 24)
	plbl.add_theme_color_override("font_color", TabletopUITheme.TEXT_DARK)
	_apply_font(plbl, _font_black)
	cta_pill.add_child(plbl)

	btn.resized.connect(func(): btn.pivot_offset = btn.size * 0.5)
	btn.button_down.connect(func():
		Haptics.tap()
		face.position.y = 5.0
		var tw := create_tween()
		tw.tween_property(btn, "scale", Vector2(0.985, 0.985), 0.06)
	)
	btn.button_up.connect(func():
		face.position.y = 0.0
		var tw := create_tween()
		tw.tween_property(btn, "scale", Vector2.ONE, 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	)
	btn.pressed.connect(_on_play_arena)
	return wrap


func _build_more_games_section() -> Control:
	var wrap := VBoxContainer.new()
	wrap.add_theme_constant_override("separation", 18)

	var hdr_row := HBoxContainer.new()
	hdr_row.add_theme_constant_override("separation", 16)
	hdr_row.alignment = BoxContainer.ALIGNMENT_CENTER
	wrap.add_child(hdr_row)

	var hdr_lbl := Label.new()
	hdr_lbl.text = "ARCADE COLLECTION"
	hdr_lbl.add_theme_font_size_override("font_size", 26)
	hdr_lbl.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0, 0.85))
	_apply_font(hdr_lbl, _font_bold)
	hdr_row.add_child(hdr_lbl)

	var hdr_line := ColorRect.new()
	hdr_line.custom_minimum_size = Vector2(0, 3)
	hdr_line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr_line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hdr_line.color = Color(1.0, 1.0, 1.0, 0.16)
	hdr_row.add_child(hdr_line)

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 20)
	grid.add_theme_constant_override("v_separation", 20)
	wrap.add_child(grid)

	var cm_sub: String = ("Best: %d" % SaveManager.chess_merge_best_score) if SaveManager.chess_merge_best_score > 0 else "2048 Piece Climb"
	var cm_card := _build_game_tile_card(
		"Chess Merge", cm_sub, "PLAY", TabletopUITheme.OBSIDIAN_FACE, Color.WHITE,
		Color("f4e4bc"), ChessConstants.W_KNIGHT, _on_play_chess_merge
	)
	_cm_sub_lbl = cm_card.get_meta("sub_label") as Label
	grid.add_child(cm_card)
	var kt_sub: String = ("Level %d" % SaveManager.knights_tour_highest_level) if SaveManager.knights_tour_highest_level > 1 else "Path Brain Puzzle"
	var kt_card := _build_game_tile_card(
		"Knight's Tour", kt_sub, "PLAY", TabletopUITheme.OBSIDIAN_FACE, Color.WHITE,
		Color("dcfce7"), ChessConstants.B_KNIGHT, _on_play_knights_tour
	)
	_kt_sub_lbl = kt_card.get_meta("sub_label") as Label
	grid.add_child(kt_card)
	var mc_sub: String = ("Level %d" % SaveManager.morph_chain_highest_level) if SaveManager.morph_chain_highest_level > 1 else "Transform Capture"
	var mc_card := _build_game_tile_card(
		"Morph Chain", mc_sub, "PLAY", TabletopUITheme.OBSIDIAN_FACE, Color.WHITE,
		Color("e4e8ff"), ChessConstants.W_QUEEN, _on_play_morph_chain
	)
	_mc_sub_lbl = mc_card.get_meta("sub_label") as Label
	grid.add_child(mc_card)
	var ks_sub: String = ("Best: %d" % SaveManager.kings_stand_best_score) if SaveManager.kings_stand_best_score > 0 else "Tactical Survival"
	var ks_card := _build_game_tile_card(
		"King's Stand", ks_sub, "PLAY", TabletopUITheme.OBSIDIAN_FACE, Color.WHITE,
		Color("fde8e8"), ChessConstants.W_KING, _on_play_kings_stand
	)
	_ks_sub_lbl = ks_card.get_meta("sub_label") as Label
	grid.add_child(ks_card)

	return wrap


func _build_teaser_card(
	title_txt: String,
	sub_txt: String,
	badge_txt: String,
	is_next: bool,
	tile_bg: Color,
	piece_code: int,
	toast_msg: String
) -> Control:
	var pill_bg := Color(1.0, 1.0, 1.0, 0.96) if is_next else Color(0.0, 0.0, 0.0, 0.24)
	var pill_fg := Color("1f2937") if is_next else Color(1.0, 1.0, 1.0, 0.92)
	var card: Array[Control] = []
	var cb := func():
		_on_teaser_tapped(card[0] as Button, toast_msg)
	var btn := _build_game_tile_card(title_txt, sub_txt, badge_txt, pill_bg, pill_fg, tile_bg, piece_code, cb)
	card.append(btn)
	return btn


func _build_game_tile_card(
	title_txt: String,
	sub_txt: String,
	badge_txt: String,
	pill_bg: Color,
	pill_fg: Color,
	tile_bg: Color,
	piece_code: int,
	on_pressed: Callable
) -> Control:
	var btn := Button.new()
	btn.focus_mode = Control.FOCUS_NONE
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.custom_minimum_size = Vector2(0, 222)

	var empty_sb := StyleBoxEmpty.new()
	btn.add_theme_stylebox_override("normal", empty_sb)
	btn.add_theme_stylebox_override("hover", empty_sb)
	btn.add_theme_stylebox_override("pressed", empty_sb)

	# Warm-Ivory 3D Mini-Slab with Maple Lip matching Royal Mate Hero aesthetics
	var lip := Panel.new()
	lip.set_anchors_preset(Control.PRESET_FULL_RECT)
	lip.offset_top = 10
	lip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var lsb := StyleBoxFlat.new()
	lsb.bg_color = TabletopUITheme.CREAM_LIP
	lsb.set_corner_radius_all(32)
	lsb.shadow_color = Color(0.0, 0.0, 0.0, 0.28)
	lsb.shadow_size = 18
	lsb.shadow_offset = Vector2(0, 8)
	lip.add_theme_stylebox_override("panel", lsb)
	btn.add_child(lip)

	var face := Panel.new()
	face.set_anchors_preset(Control.PRESET_FULL_RECT)
	face.offset_bottom = -10
	face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fsb := StyleBoxFlat.new()
	fsb.bg_color = TabletopUITheme.CREAM_FACE
	fsb.border_color = TabletopUITheme.CREAM_BORDER
	fsb.set_border_width_all(2)
	fsb.set_corner_radius_all(30)
	face.add_theme_stylebox_override("panel", fsb)
	btn.add_child(face)

	var col := VBoxContainer.new()
	col.set_anchors_preset(Control.PRESET_FULL_RECT)
	col.offset_left = 22
	col.offset_right = -22
	col.offset_top = 18
	col.offset_bottom = -16
	col.add_theme_constant_override("separation", 8)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	face.add_child(col)

	var top_bar := HBoxContainer.new()
	top_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(top_bar)

	# Beveled Piece Icon Tile (matching Royal Mate's cream/maple framed piece aesthetics)
	var icon_lip := PanelContainer.new()
	icon_lip.custom_minimum_size = Vector2(84, 88)
	icon_lip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ilsb := StyleBoxFlat.new()
	ilsb.bg_color = TabletopUITheme.CREAM_LIP
	ilsb.set_corner_radius_all(22)
	ilsb.content_margin_bottom = 5
	icon_lip.add_theme_stylebox_override("panel", ilsb)
	top_bar.add_child(icon_lip)

	var icon_box := PanelContainer.new()
	icon_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var isb := StyleBoxFlat.new()
	isb.bg_color = tile_bg
	isb.border_color = TabletopUITheme.CREAM_LIP
	isb.set_border_width_all(2)
	isb.set_corner_radius_all(20)
	isb.set_content_margin_all(4)
	icon_box.add_theme_stylebox_override("panel", isb)
	icon_lip.add_child(icon_box)

	var icon_tr := TextureRect.new()
	icon_tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon_tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon_tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var p_path := ChessConstants.piece_texture_path(piece_code)
	if ResourceLoader.exists(p_path):
		icon_tr.texture = load(p_path)
	icon_box.add_child(icon_tr)

	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_bar.add_child(sp)

	# Chunky 3D Obsidian PLAY Pill
	var pill_lip := PanelContainer.new()
	pill_lip.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	pill_lip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var plsb := StyleBoxFlat.new()
	plsb.bg_color = TabletopUITheme.OBSIDIAN_LIP
	plsb.set_corner_radius_all(16)
	plsb.content_margin_bottom = 5
	pill_lip.add_theme_stylebox_override("panel", plsb)
	top_bar.add_child(pill_lip)

	var pill := PanelContainer.new()
	pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var psb := StyleBoxFlat.new()
	psb.bg_color = pill_bg
	psb.set_corner_radius_all(14)
	psb.content_margin_left = 18
	psb.content_margin_right = 18
	psb.content_margin_top = 6
	psb.content_margin_bottom = 6
	pill.add_theme_stylebox_override("panel", psb)
	pill_lip.add_child(pill)

	var blbl := Label.new()
	blbl.text = badge_txt
	blbl.add_theme_font_size_override("font_size", 21)
	blbl.add_theme_color_override("font_color", pill_fg)
	_apply_font(blbl, _font_black)
	pill.add_child(blbl)

	var text_sp := Control.new()
	text_sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	text_sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(text_sp)

	var titles := VBoxContainer.new()
	titles.add_theme_constant_override("separation", 2)
	titles.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(titles)

	var t_lbl := Label.new()
	t_lbl.text = title_txt
	t_lbl.add_theme_font_size_override("font_size", 34)
	t_lbl.add_theme_color_override("font_color", TabletopUITheme.TEXT_DARK)
	_apply_font(t_lbl, _font_black)
	titles.add_child(t_lbl)

	var s_lbl := Label.new()
	s_lbl.text = sub_txt
	s_lbl.add_theme_font_size_override("font_size", 22)
	s_lbl.add_theme_color_override("font_color", TabletopUITheme.TEXT_BRONZE)
	_apply_font(s_lbl, _font_bold)
	titles.add_child(s_lbl)
	btn.set_meta("sub_label", s_lbl)

	btn.resized.connect(func():
		btn.pivot_offset = btn.size * 0.5
		icon_lip.pivot_offset = icon_lip.size * 0.5
	)
	btn.mouse_entered.connect(func():
		fsb.bg_color = TabletopUITheme.CREAM_FACE.lightened(0.03)
	)
	btn.mouse_exited.connect(func():
		fsb.bg_color = TabletopUITheme.CREAM_FACE
	)
	btn.button_down.connect(func():
		Haptics.tap()
		face.position.y = 5.0
		var tw := create_tween().set_parallel(true)
		tw.tween_property(btn, "scale", Vector2(0.96, 0.96), 0.06)
		tw.tween_property(icon_lip, "scale", Vector2(1.08, 1.08), 0.08).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	)
	btn.button_up.connect(func():
		face.position.y = 0.0
		var tw := create_tween().set_parallel(true)
		tw.tween_property(btn, "scale", Vector2.ONE, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(icon_lip, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	)
	btn.pressed.connect(on_pressed)
	return btn


func _build_footer_pill() -> Control:
	var center := CenterContainer.new()
	var pill := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.0, 0.0, 0.0, 0.22)
	sb.set_corner_radius_all(24)
	sb.content_margin_left = 28
	sb.content_margin_right = 28
	sb.content_margin_top = 12
	sb.content_margin_bottom = 12
	pill.add_theme_stylebox_override("panel", sb)
	center.add_child(pill)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 12)
	hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	pill.add_child(hbox)

	var dot := Panel.new()
	dot.custom_minimum_size = Vector2(14, 14)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var dsb := StyleBoxFlat.new()
	dsb.bg_color = Color("7dffb3")
	dsb.set_corner_radius_all(7)
	dot.add_theme_stylebox_override("panel", dsb)
	hbox.add_child(dot)

	var lbl := Label.new()
	lbl.text = "Instant Play  •  6 Chess Modes"
	lbl.add_theme_font_size_override("font_size", 24)
	lbl.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0, 0.88))
	_apply_font(lbl, _font_medium)
	hbox.add_child(lbl)

	return center


func _build_toast() -> void:
	var holder := CenterContainer.new()
	holder.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	holder.offset_top = -188
	holder.offset_bottom = -84
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(holder)

	_toast_panel = PanelContainer.new()
	_toast_panel.visible = false
	_toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tsb := StyleBoxFlat.new()
	tsb.bg_color = Color(0.10, 0.13, 0.18, 0.95)
	tsb.border_color = Color(1.0, 1.0, 1.0, 0.20)
	tsb.set_border_width_all(2)
	tsb.set_corner_radius_all(26)
	tsb.content_margin_left = 30
	tsb.content_margin_right = 30
	tsb.content_margin_top = 14
	tsb.content_margin_bottom = 14
	_toast_panel.add_theme_stylebox_override("panel", tsb)
	holder.add_child(_toast_panel)

	_toast_lbl = Label.new()
	_toast_lbl.add_theme_font_size_override("font_size", 26)
	_toast_lbl.add_theme_color_override("font_color", Color.WHITE)
	_apply_font(_toast_lbl, _font_medium)
	_toast_panel.add_child(_toast_lbl)


func _play_entrance_animation() -> void:
	var items: Array[Control] = [_top_bar, _title_box, _hero_wrap, _arena_banner, _more_wrap, _footer_pill]
	for idx in range(items.size()):
		var ctrl: Control = items[idx]
		if ctrl == null:
			continue
		ctrl.pivot_offset = ctrl.size * 0.5
		ctrl.modulate.a = 0.0
		ctrl.scale = Vector2(0.92, 0.92)
		var delay: float = float(idx) * 0.06
		var tw := create_tween().set_parallel(true)
		tw.tween_property(ctrl, "modulate:a", 1.0, 0.22).set_delay(delay)
		tw.tween_property(ctrl, "scale", Vector2.ONE, 0.34).set_delay(delay).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

	if _play_holder != null:
		_play_holder.pivot_offset = _play_holder.size * 0.5
		_hero_pulse_tween = create_tween().set_loops()
		_hero_pulse_tween.tween_interval(1.1)
		_hero_pulse_tween.tween_property(_play_holder, "scale", Vector2(1.028, 1.028), 0.72).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		_hero_pulse_tween.tween_property(_play_holder, "scale", Vector2.ONE, 0.72).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func _apply_safe_area_margins() -> void:
	if _root_margin == null:
		return
	var win_sz := Vector2(DisplayServer.window_get_size())
	var safe := DisplayServer.get_display_safe_area()
	var top_px: float = 0.0
	var bottom_px: float = 0.0
	if safe.size.x > 0 and safe.size.y > 0 and win_sz.y > 0.0 and size.y > 0.0:
		var scale_y: float = size.y / win_sz.y
		top_px = clampf(float(safe.position.y) * scale_y, 0.0, 220.0)
		bottom_px = clampf((win_sz.y - float(safe.position.y + safe.size.y)) * scale_y, 0.0, 180.0)

	_root_margin.add_theme_constant_override("margin_top", int(clampf(top_px + 22.0, 72.0, 196.0)))
	_root_margin.add_theme_constant_override("margin_bottom", int(clampf(bottom_px + 32.0, 48.0, 176.0)))


func _on_mascot_tapped() -> void:
	_sfx.play_hint(1)
	Haptics.tap()
	if _mascot_btn != null:
		_mascot_btn.pivot_offset = _mascot_btn.size * 0.5
		var tw := create_tween()
		tw.tween_property(_mascot_btn, "rotation_degrees", -7.0, 0.05)
		tw.parallel().tween_property(_mascot_btn, "scale", Vector2(0.92, 0.92), 0.05)
		tw.tween_property(_mascot_btn, "rotation_degrees", 7.0, 0.07)
		tw.parallel().tween_property(_mascot_btn, "scale", Vector2(1.08, 1.08), 0.07)
		tw.tween_property(_mascot_btn, "rotation_degrees", 0.0, 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(_mascot_btn, "scale", Vector2.ONE, 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_show_toast("Pocket King Mascot — Ready to play!")


func _on_teaser_tapped(btn: Button, msg: String) -> void:
	_sfx.play_select()
	Haptics.tap()

	btn.pivot_offset = btn.size * 0.5
	var jtw := create_tween()
	jtw.tween_property(btn, "rotation_degrees", -2.5, 0.05)
	jtw.parallel().tween_property(btn, "scale", Vector2(0.95, 0.95), 0.05)
	jtw.tween_property(btn, "rotation_degrees", 2.5, 0.06)
	jtw.parallel().tween_property(btn, "scale", Vector2(1.03, 1.03), 0.06)
	jtw.tween_property(btn, "rotation_degrees", 0.0, 0.11).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	jtw.parallel().tween_property(btn, "scale", Vector2.ONE, 0.11).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

	_show_toast(msg)


func _show_toast(msg: String) -> void:
	if _toast_tween and _toast_tween.is_valid():
		_toast_tween.kill()
	_toast_lbl.text = msg
	_toast_panel.visible = true
	_toast_panel.modulate.a = 0.0
	_toast_tween = create_tween()
	_toast_tween.tween_property(_toast_panel, "modulate:a", 1.0, 0.14)
	_toast_tween.tween_interval(1.6)
	_toast_tween.tween_property(_toast_panel, "modulate:a", 0.0, 0.24)
	_toast_tween.tween_callback(func(): _toast_panel.visible = false)


func _launch_game(scene_path: String) -> void:
	if _transitioning or SceneTransition.is_transitioning():
		return
	_transitioning = true
	_sfx.play_ui_tap()
	Haptics.move()
	SceneTransition.change_scene(scene_path, SceneTransition.Style.CHESS_GRID, Color("111822"), 0.28, 0.36)


func _on_play_royal_mate() -> void:
	_launch_game("res://scenes/Main.tscn")


func _on_play_chess_merge() -> void:
	_launch_game("res://scenes/ChessMerge.tscn")


func _on_play_knights_tour() -> void:
	_launch_game("res://scenes/KnightsTour.tscn")


func _on_play_morph_chain() -> void:
	_launch_game("res://scenes/MorphChain.tscn")


func _on_play_kings_stand() -> void:
	_launch_game("res://scenes/KingsStand.tscn")


func _on_play_arena() -> void:
	if _transitioning or SceneTransition.is_transitioning():
		return
	_sfx.play_ui_tap()
	Haptics.move()
	_mm_overlay.start_search()


func _on_arena_match_ready(_cfg: Dictionary) -> void:
	_launch_game("res://scenes/ArenaMatch.tscn")


func _toggle_sound() -> void:
	SaveManager.sound_enabled = not SaveManager.sound_enabled
	SaveManager.save_progress()
	_sfx.set_sound_enabled(SaveManager.sound_enabled)
	if SaveManager.sound_enabled:
		_sfx.play_ui_tap()
	_sound_btn.icon_kind = CircleIconButton.IconKind.SOUND_ON if SaveManager.sound_enabled else CircleIconButton.IconKind.SOUND_OFF
	_sound_btn.queue_redraw()


func _open_cloud_save() -> void:
	Haptics.tap()
	if _sfx and SaveManager.sound_enabled:
		_sfx.play_ui_tap()
	if _cloud_popup:
		_cloud_popup.show_modal()


func _on_cloud_status_changed(_signed_in: bool, _player_name: String, _status_text: String) -> void:
	_refresh_cloud_badge()


func _refresh_cloud_badge() -> void:
	if not _cloud_btn:
		return
	var summary: Dictionary = SaveManager.get_cloud_summary()
	if bool(summary.get("signed_in", false)):
		_cloud_btn.badge_color = Color("34d399")
	elif bool(summary.get("android", false)):
		_cloud_btn.badge_color = Color("f59e0b")
	else:
		_cloud_btn.badge_color = Color(0.0, 0.0, 0.0, 0.0)
	_cloud_btn.queue_redraw()


func _refresh_progression_labels() -> void:
	var spec := PuzzleGenerator.get_level_spec(SaveManager.current_level)
	if _hero_lv_lbl:
		_hero_lv_lbl.text = "LEVEL %d  •  MATE IN %d" % [SaveManager.current_level, int(spec.mate_in)]
	if _hero_play_lbl:
		_hero_play_lbl.text = "PLAY LEVEL %d" % SaveManager.current_level
	if _cm_sub_lbl:
		_cm_sub_lbl.text = ("Best: %d" % SaveManager.chess_merge_best_score) if SaveManager.chess_merge_best_score > 0 else "2048 Piece Climb"
	if _kt_sub_lbl:
		_kt_sub_lbl.text = ("Level %d" % SaveManager.knights_tour_highest_level) if SaveManager.knights_tour_highest_level > 1 else "Path Brain Puzzle"
	if _mc_sub_lbl:
		_mc_sub_lbl.text = ("Level %d" % SaveManager.morph_chain_highest_level) if SaveManager.morph_chain_highest_level > 1 else "Transform Capture"
	if _ks_sub_lbl:
		_ks_sub_lbl.text = ("Best: %d" % SaveManager.kings_stand_best_score) if SaveManager.kings_stand_best_score > 0 else "Tactical Survival"
