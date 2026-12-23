@warning_ignore("integer_division")
class_name ArenaMatchmakingOverlay
extends Control

## Full-screen gamified Roulette Shuffle & VS Clash matchmaking overlay.
## Runs cleanly in-place over Hub or ArenaMatch without intermediate lobby screens,
## using Pocket King's Tactile 3D Obsidian-Gold & Warm-Ivory design language.

signal match_ready(match_cfg: Dictionary)
signal cancelled

const FONT_BLACK_PATH := "res://assets/fonts/Outfit-Black.ttf"
const FONT_BOLD_PATH := "res://assets/fonts/Outfit-Bold.ttf"
const FONT_MED_PATH := "res://assets/fonts/Outfit-Medium.ttf"
const MASCOT_TEX := "res://assets/android_icon_fg_432.png"

const CARD_W: float = 324.0
const CARD_GAP: float = 22.0
const CARD_STEP: float = CARD_W + CARD_GAP
const REEL_COUNT: int = 24
const WINNER_IDX: int = 19

var _font_black: Font
var _font_bold: Font
var _font_medium: Font

var _sfx: SoundFX
var _bg: ColorRect
var _margin: MarginContainer
var _online_dot: Panel
var _online_lbl: Label
var _title_lbl: Label
var _sub_lbl: Label

var _you_sec_lbl: Label
var _you_card_lip: PanelContainer
var _you_card_face: PanelContainer
var _you_status_lbl: Label
var _you_side_tex: TextureRect
var _you_mystery_lbl: Label
var _you_side_face: PanelContainer

var _vs_wrap: Control
var _vs_ring: Panel
var _vs_pill: PanelContainer
var _vs_badge: Label

var _opp_sec_lbl: Label
var _opp_sec_line: ColorRect
var _reel_clip: Control
var _reel_strip: HBoxContainer
var _target_frame: Panel
var _winner_card_lip: PanelContainer
var _winner_card_face: PanelContainer
var _flash_rect: ColorRect
var _cancel_btn: Button

var _active: bool = false
var _locked: bool = false
var _search_gen: int = 0
var _spin_t: float = 0.0
var _spin_dur: float = 2.25
var _idle_pulse_t: float = 0.0
var _last_tick_idx: int = -1
var _start_x: float = 0.0
var _target_x: float = 0.0
var _pending_cfg: Dictionary = {}
var _reel_cards: Array[Dictionary] = []
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _ready() -> void:
	visible = false
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_rng.randomize()

	if ResourceLoader.exists(FONT_BLACK_PATH):
		_font_black = load(FONT_BLACK_PATH)
	if ResourceLoader.exists(FONT_BOLD_PATH):
		_font_bold = load(FONT_BOLD_PATH)
	if ResourceLoader.exists(FONT_MED_PATH):
		_font_medium = load(FONT_MED_PATH)

	_sfx = SoundFX.new()
	add_child(_sfx)
	_sfx.set_sound_enabled(SaveManager.sound_enabled)

	_build_ui()
	resized.connect(_sync_layout_bounds)
	call_deferred("_sync_layout_bounds")


func _apply_font(ctrl: Control, f: Font) -> void:
	if ctrl != null and f != null:
		ctrl.add_theme_font_override("font", f)


func _build_ui() -> void:
	# Deep midnight arena backdrop with subtle radial battle spotlight (high opacity so Hub doesn't muddy UI)
	_bg = ColorRect.new()
	_bg.color = Color(0.04, 0.06, 0.11, 0.98)
	_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg_sh := Shader.new()
	bg_sh.code = """
shader_type canvas_item;
void fragment() {
	vec2 centered = (UV - vec2(0.5, 0.46)) * vec2(1.0, 1.75);
	float d = length(centered);
	vec3 core = vec3(0.095, 0.145, 0.245);
	vec3 mid  = vec3(0.045, 0.070, 0.125);
	vec3 edge = vec3(0.020, 0.032, 0.062);
	float spot = exp(-d * d * 2.4);
	float glow_halo = exp(-pow(d - 0.34, 2.0) * 32.0) * 0.035;
	vec3 col = mix(edge, mix(mid, core, spot), clamp(spot * 1.4, 0.0, 1.0)) + vec3(0.90, 0.74, 0.34) * glow_halo;
	COLOR = vec4(col, 0.98);
}
"""
	var bg_mat := ShaderMaterial.new()
	bg_mat.shader = bg_sh
	_bg.material = bg_mat
	add_child(_bg)

	_margin = MarginContainer.new()
	_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_margin.add_theme_constant_override("margin_left", 32)
	_margin.add_theme_constant_override("margin_right", 32)
	_margin.add_theme_constant_override("margin_top", 84)
	_margin.add_theme_constant_override("margin_bottom", 68)
	add_child(_margin)

	var root_vbox := VBoxContainer.new()
	root_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_vbox.add_theme_constant_override("separation", 14)
	_margin.add_child(root_vbox)

	# --- PROPER TOP ARENA HEADER ---
	var hdr_box := VBoxContainer.new()
	hdr_box.alignment = BoxContainer.ALIGNMENT_CENTER
	hdr_box.add_theme_constant_override("separation", 10)
	root_vbox.add_child(hdr_box)

	var online_center := CenterContainer.new()
	hdr_box.add_child(online_center)
	var online_pill := PanelContainer.new()
	var opsb := StyleBoxFlat.new()
	opsb.bg_color = TabletopUITheme.OBSIDIAN_FACE
	opsb.border_color = Color("34d399")
	opsb.set_border_width_all(2)
	opsb.set_corner_radius_all(22)
	opsb.shadow_color = Color(0.0, 0.0, 0.0, 0.30)
	opsb.shadow_size = 10
	opsb.shadow_offset = Vector2(0, 4)
	opsb.content_margin_left = 20
	opsb.content_margin_right = 20
	opsb.content_margin_top = 8
	opsb.content_margin_bottom = 8
	online_pill.add_theme_stylebox_override("panel", opsb)
	online_center.add_child(online_pill)

	var op_row := HBoxContainer.new()
	op_row.add_theme_constant_override("separation", 10)
	op_row.alignment = BoxContainer.ALIGNMENT_CENTER
	online_pill.add_child(op_row)

	_online_dot = Panel.new()
	_online_dot.custom_minimum_size = Vector2(14, 14)
	_online_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var dsb := StyleBoxFlat.new()
	dsb.bg_color = Color("34d399")
	dsb.set_corner_radius_all(7)
	_online_dot.add_theme_stylebox_override("panel", dsb)
	op_row.add_child(_online_dot)

	_online_lbl = Label.new()
	_online_lbl.text = "168 Players Online"
	_online_lbl.add_theme_font_size_override("font_size", 22)
	_online_lbl.add_theme_color_override("font_color", Color("d1fae5"))
	_apply_font(_online_lbl, _font_bold)
	op_row.add_child(_online_lbl)

	_title_lbl = Label.new()
	_title_lbl.text = "FINDING OPPONENT"
	_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_lbl.add_theme_font_size_override("font_size", 56)
	_title_lbl.add_theme_color_override("font_color", Color.WHITE)
	_title_lbl.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.40))
	_title_lbl.add_theme_constant_override("shadow_offset_y", 5)
	_apply_font(_title_lbl, _font_black)
	hdr_box.add_child(_title_lbl)

	_sub_lbl = Label.new()
	_sub_lbl.text = "1v1 Live Chess • 10 Min Rapid"
	_sub_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_sub_lbl.add_theme_font_size_override("font_size", 25)
	_sub_lbl.add_theme_color_override("font_color", TabletopUITheme.TEXT_LIGHT_SUB)
	_apply_font(_sub_lbl, _font_medium)
	hdr_box.add_child(_sub_lbl)

	var top_sp := Control.new()
	top_sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	top_sp.size_flags_stretch_ratio = 0.28
	root_vbox.add_child(top_sp)

	# --- SECTION HEADER: YOU ---
	var you_sec := _make_section_header("YOU", TabletopUITheme.GOLD_ACCENT, Color(0.898, 0.741, 0.341, 0.28))
	_you_sec_lbl = you_sec.label
	root_vbox.add_child(you_sec.row)

	# --- TACTILE 3D OBSIDIAN-GOLD YOUR BATTLE CARD ---
	_you_card_lip = PanelContainer.new()
	_you_card_lip.custom_minimum_size = Vector2(0, 168)
	_you_card_face = PanelContainer.new()
	TabletopUITheme.apply_obsidian_slab(_you_card_lip, _you_card_face, TabletopUITheme.GOLD_RIM, 34, 10, 0.38)
	var yf_sb: StyleBoxFlat = _you_card_face.get_theme_stylebox("panel")
	yf_sb.content_margin_left = 26
	yf_sb.content_margin_right = 26
	yf_sb.content_margin_top = 18
	yf_sb.content_margin_bottom = 18
	_you_card_lip.add_child(_you_card_face)
	root_vbox.add_child(_you_card_lip)

	var you_row := HBoxContainer.new()
	you_row.add_theme_constant_override("separation", 20)
	you_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_you_card_face.add_child(you_row)

	var mascot_lip := PanelContainer.new()
	mascot_lip.custom_minimum_size = Vector2(102, 106)
	mascot_lip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var ml_sb := StyleBoxFlat.new()
	ml_sb.bg_color = TabletopUITheme.CREAM_LIP
	ml_sb.set_corner_radius_all(52)
	ml_sb.content_margin_bottom = 5
	mascot_lip.add_theme_stylebox_override("panel", ml_sb)
	you_row.add_child(mascot_lip)

	var mascot_coin := PanelContainer.new()
	var msb := StyleBoxFlat.new()
	msb.bg_color = Color.WHITE
	msb.border_color = TabletopUITheme.GOLD_ACCENT
	msb.set_border_width_all(3)
	msb.set_corner_radius_all(50)
	mascot_coin.add_theme_stylebox_override("panel", msb)
	mascot_lip.add_child(mascot_coin)

	var m_tex := TextureRect.new()
	m_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	m_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	if ResourceLoader.exists(MASCOT_TEX):
		m_tex.texture = load(MASCOT_TEX)
	mascot_coin.add_child(m_tex)

	var y_txt := VBoxContainer.new()
	y_txt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	y_txt.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	y_txt.add_theme_constant_override("separation", 4)
	you_row.add_child(y_txt)

	var you_name := Label.new()
	you_name.text = "You"
	you_name.add_theme_font_size_override("font_size", 42)
	you_name.add_theme_color_override("font_color", Color.WHITE)
	_apply_font(you_name, _font_black)
	y_txt.add_child(you_name)

	_you_status_lbl = Label.new()
	_you_status_lbl.text = "Searching arena..."
	_you_status_lbl.add_theme_font_size_override("font_size", 24)
	_you_status_lbl.add_theme_color_override("font_color", TabletopUITheme.GOLD_ACCENT)
	_apply_font(_you_status_lbl, _font_bold)
	y_txt.add_child(_you_status_lbl)

	# Side Token: shows '?' while spinning, flips onto White or Black King upon Match Lock
	var side_lip := PanelContainer.new()
	side_lip.custom_minimum_size = Vector2(96, 100)
	side_lip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var sl_sb := StyleBoxFlat.new()
	sl_sb.bg_color = TabletopUITheme.CREAM_LIP
	sl_sb.set_corner_radius_all(24)
	sl_sb.content_margin_bottom = 6
	side_lip.add_theme_stylebox_override("panel", sl_sb)
	you_row.add_child(side_lip)

	_you_side_face = PanelContainer.new()
	var sbs := StyleBoxFlat.new()
	sbs.bg_color = TabletopUITheme.CREAM_FACE
	sbs.border_color = TabletopUITheme.CREAM_BORDER
	sbs.set_border_width_all(2)
	sbs.set_corner_radius_all(22)
	_you_side_face.add_theme_stylebox_override("panel", sbs)
	side_lip.add_child(_you_side_face)

	_you_side_tex = TextureRect.new()
	_you_side_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_you_side_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_you_side_tex.visible = false
	_you_side_face.add_child(_you_side_tex)

	_you_mystery_lbl = Label.new()
	_you_mystery_lbl.text = "?"
	_you_mystery_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_you_mystery_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_you_mystery_lbl.add_theme_font_size_override("font_size", 46)
	_you_mystery_lbl.add_theme_color_override("font_color", TabletopUITheme.TEXT_BRONZE)
	_apply_font(_you_mystery_lbl, _font_black)
	_you_side_face.add_child(_you_mystery_lbl)

	# --- GENEROUS BREATHING SPACE & EXPLODING 3D GOLD VS SHIELD CENTERPIECE ---
	var vs_top_gap := Control.new()
	vs_top_gap.custom_minimum_size = Vector2(0, 30)
	root_vbox.add_child(vs_top_gap)

	_vs_wrap = Control.new()
	_vs_wrap.custom_minimum_size = Vector2(0, 126)
	root_vbox.add_child(_vs_wrap)

	var vs_line := ColorRect.new()
	vs_line.set_anchors_preset(Control.PRESET_HCENTER_WIDE)
	vs_line.offset_top = -2
	vs_line.offset_bottom = 2
	vs_line.color = Color(0.898, 0.741, 0.341, 0.28)
	_vs_wrap.add_child(vs_line)

	var vs_center := CenterContainer.new()
	vs_center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_vs_wrap.add_child(vs_center)

	_vs_ring = Panel.new()
	_vs_ring.custom_minimum_size = Vector2(118, 118)
	var rs := StyleBoxFlat.new()
	rs.bg_color = Color(1, 0.85, 0.25, 0.0)
	rs.border_color = TabletopUITheme.GOLD_ACCENT
	rs.set_border_width_all(6)
	rs.set_corner_radius_all(59)
	_vs_ring.add_theme_stylebox_override("panel", rs)
	_vs_ring.modulate.a = 0.0
	vs_center.add_child(_vs_ring)

	var vs_lip := PanelContainer.new()
	vs_lip.custom_minimum_size = Vector2(112, 118)
	var vsl_sb := StyleBoxFlat.new()
	vsl_sb.bg_color = TabletopUITheme.GOLD_LIP
	vsl_sb.set_corner_radius_all(56)
	vsl_sb.content_margin_bottom = 7
	vsl_sb.shadow_color = Color(0, 0, 0, 0.45)
	vsl_sb.shadow_size = 20
	vsl_sb.shadow_offset = Vector2(0, 8)
	vs_lip.add_theme_stylebox_override("panel", vsl_sb)
	vs_center.add_child(vs_lip)

	_vs_pill = PanelContainer.new()
	var vsp := StyleBoxFlat.new()
	vsp.bg_color = TabletopUITheme.GOLD_ACCENT
	vsp.border_color = Color("fef9c3")
	vsp.set_border_width_all(3)
	vsp.set_corner_radius_all(54)
	_vs_pill.add_theme_stylebox_override("panel", vsp)
	vs_lip.add_child(_vs_pill)

	_vs_badge = Label.new()
	_vs_badge.text = "VS"
	_vs_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_vs_badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_vs_badge.add_theme_font_size_override("font_size", 46)
	_vs_badge.add_theme_color_override("font_color", TabletopUITheme.TEXT_DARK)
	_apply_font(_vs_badge, _font_black)
	_vs_pill.add_child(_vs_badge)

	var vs_bot_gap := Control.new()
	vs_bot_gap.custom_minimum_size = Vector2(0, 30)
	root_vbox.add_child(vs_bot_gap)

	# --- SECTION HEADER: OPPONENT ---
	var opp_sec := _make_section_header("OPPONENT", Color(1.0, 1.0, 1.0, 0.85), Color(1.0, 1.0, 1.0, 0.18))
	_opp_sec_lbl = opp_sec.label
	_opp_sec_line = opp_sec.line
	root_vbox.add_child(opp_sec.row)

	# --- ROULETTE SHUFFLE STAGE WITH SOFT EDGE VIGNETTES & TARGET FRAME ---
	var reel_stage := PanelContainer.new()
	reel_stage.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	reel_stage.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
	var rss := StyleBoxFlat.new()
	rss.bg_color = Color(0.035, 0.055, 0.098, 1.0)
	rss.border_color = Color(0.898, 0.741, 0.341, 0.28)
	rss.set_border_width_all(2)
	rss.set_corner_radius_all(38)
	rss.content_margin_top = 12
	rss.content_margin_bottom = 12
	reel_stage.add_theme_stylebox_override("panel", rss)
	root_vbox.add_child(reel_stage)

	_reel_clip = Control.new()
	_reel_clip.custom_minimum_size = Vector2(0, 272)
	_reel_clip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_reel_clip.clip_contents = true
	reel_stage.add_child(_reel_clip)

	# Stationary Center Gold Spotlight Frame behind the center slot
	_target_frame = Panel.new()
	_target_frame.set_anchors_preset(Control.PRESET_CENTER)
	_target_frame.offset_left = -(CARD_W * 0.5 + 10.0)
	_target_frame.offset_right = (CARD_W * 0.5 + 10.0)
	_target_frame.offset_top = -132
	_target_frame.offset_bottom = 132
	_target_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tfsb := StyleBoxFlat.new()
	tfsb.bg_color = Color(1.0, 0.88, 0.45, 0.08)
	tfsb.border_color = TabletopUITheme.GOLD_ACCENT
	tfsb.set_border_width_all(3)
	tfsb.set_corner_radius_all(36)
	tfsb.shadow_color = Color(1.0, 0.84, 0.28, 0.22)
	tfsb.shadow_size = 24
	_target_frame.add_theme_stylebox_override("panel", tfsb)
	_reel_clip.add_child(_target_frame)

	_reel_strip = HBoxContainer.new()
	_reel_strip.add_theme_constant_override("separation", int(CARD_GAP))
	_reel_strip.position = Vector2(0, 12)
	_reel_clip.add_child(_reel_strip)

	# Soft Left & Right Edge Vignettes so spinning cards smoothly emerge & fade instead of flat-clipping
	_add_edge_fade(_reel_clip, true)
	_add_edge_fade(_reel_clip, false)

	var bot_sp := Control.new()
	bot_sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	bot_sp.size_flags_stretch_ratio = 0.38
	root_vbox.add_child(bot_sp)

	# --- TACTILE 3D CANCEL BUTTON ---
	var cancel_center := CenterContainer.new()
	root_vbox.add_child(cancel_center)

	_cancel_btn = TabletopUITheme.create_3d_button(
		"Cancel Search",
		TabletopUITheme.OBSIDIAN_DARK_ALT,
		TabletopUITheme.OBSIDIAN_LIP,
		Color("e2e8f0"),
		_font_bold,
		28,
		84.0,
		24,
		7,
		Color(1.0, 1.0, 1.0, 0.16)
	)
	_cancel_btn.custom_minimum_size = Vector2(340, 84)
	_cancel_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_cancel_btn.pressed.connect(cancel)
	cancel_center.add_child(_cancel_btn)

	# Fullscreen lock-on flash overlay
	_flash_rect = ColorRect.new()
	_flash_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_flash_rect.color = Color(1.0, 0.94, 0.72, 0.0)
	_flash_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_flash_rect)


func _make_section_header(title_txt: String, text_col: Color, line_col: Color) -> Dictionary:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	row.alignment = BoxContainer.ALIGNMENT_CENTER

	var lbl := Label.new()
	lbl.text = title_txt
	lbl.add_theme_font_size_override("font_size", 23)
	lbl.add_theme_color_override("font_color", text_col)
	_apply_font(lbl, _font_bold)
	row.add_child(lbl)

	var line := ColorRect.new()
	line.custom_minimum_size = Vector2(0, 3)
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.color = line_col
	row.add_child(line)
	return { "row": row, "label": lbl, "line": line }


func _add_edge_fade(parent_ctrl: Control, is_left: bool) -> void:
	var grad := Gradient.new()
	grad.set_color(0, Color(0.025, 0.04, 0.08, 0.96) if is_left else Color(0.025, 0.04, 0.08, 0.0))
	grad.set_color(1, Color(0.025, 0.04, 0.08, 0.0) if is_left else Color(0.025, 0.04, 0.08, 0.96))
	var gtex := GradientTexture2D.new()
	gtex.gradient = grad
	gtex.fill_from = Vector2(0.0, 0.5)
	gtex.fill_to = Vector2(1.0, 0.5)
	var tr := TextureRect.new()
	tr.texture = gtex
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_SCALE
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if is_left:
		tr.set_anchors_preset(Control.PRESET_LEFT_WIDE)
		tr.offset_right = 150
	else:
		tr.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
		tr.offset_left = -150
	parent_ctrl.add_child(tr)


func _sync_layout_bounds() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if _bg != null:
		_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if _margin != null:
		_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if _flash_rect != null:
		_flash_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func start_search() -> void:
	_sfx.set_sound_enabled(SaveManager.sound_enabled)
	_sync_layout_bounds()
	_search_gen += 1
	_active = true
	_locked = false
	_spin_t = 0.0
	_idle_pulse_t = 0.0
	_spin_dur = _rng.randf_range(2.15, 2.55)
	_last_tick_idx = -1
	visible = true

	_online_lbl.text = "%d Players Online" % _rng.randi_range(142, 194)
	_title_lbl.text = "FINDING OPPONENT"
	_title_lbl.add_theme_color_override("font_color", Color.WHITE)
	_sub_lbl.text = "1v1 Live Chess • 10 Min Rapid"
	_you_status_lbl.text = "Searching arena..."
	_you_status_lbl.add_theme_color_override("font_color", TabletopUITheme.GOLD_ACCENT)
	if _opp_sec_lbl != null:
		_opp_sec_lbl.text = "OPPONENT"
		_opp_sec_lbl.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0, 0.85))
	if _opp_sec_line != null:
		_opp_sec_line.color = Color(1.0, 1.0, 1.0, 0.18)

	_you_side_tex.visible = false
	_you_mystery_lbl.visible = true
	_cancel_btn.visible = true
	_cancel_btn.disabled = false
	_cancel_btn.modulate.a = 1.0
	_cancel_btn.mouse_filter = Control.MOUSE_FILTER_STOP
	_vs_ring.modulate.a = 0.0
	_vs_wrap.scale = Vector2.ONE
	var tf_sb: StyleBoxFlat = _target_frame.get_theme_stylebox("panel").duplicate()
	tf_sb.bg_color = Color(1.0, 0.88, 0.45, 0.08)
	tf_sb.border_color = TabletopUITheme.GOLD_ACCENT
	_target_frame.add_theme_stylebox_override("panel", tf_sb)
	_target_frame.modulate = Color(1, 1, 1, 0.72)

	var opp := ArenaMatchEngine.generate_matched_opponent(SaveManager.arena_skill)
	var player_color := ChessConstants.WHITE if _rng.randf() < 0.5 else ChessConstants.BLACK
	_pending_cfg = {
		"player_color": player_color,
		"time_minutes": 10,
		"opponent": opp,
	}

	_populate_reel(opp)
	call_deferred("_align_reel_bounds")


func _align_reel_bounds() -> void:
	var clip_w: float = _reel_clip.size.x
	if clip_w <= 10.0:
		clip_w = maxf(360.0, size.x - 68.0)
	_start_x = clip_w * 0.5 - CARD_W * 0.5 - 1.0 * CARD_STEP
	_target_x = clip_w * 0.5 - CARD_W * 0.5 - float(WINNER_IDX) * CARD_STEP
	_reel_strip.position.x = _start_x


func _populate_reel(winner_opp: Dictionary) -> void:
	for ch in _reel_strip.get_children():
		ch.queue_free()
	_reel_cards.clear()
	_winner_card_face = null
	_winner_card_lip = null

	var prev_name: String = ""
	var winner_name: String = str(winner_opp.get("name", ""))
	var near_names: Array[String] = [winner_name]
	for i in range(REEL_COUNT):
		var prof: Dictionary
		if i == WINNER_IDX:
			prof = winner_opp
		else:
			prof = ArenaMatchEngine.generate_matched_opponent(SaveManager.arena_skill, prev_name)
			if abs(i - WINNER_IDX) <= 3:
				for _try in range(12):
					var cand_name := str(prof.get("name", ""))
					if not (cand_name in near_names) and cand_name != prev_name:
						break
					prof = ArenaMatchEngine.generate_matched_opponent(SaveManager.arena_skill, winner_name)
				near_names.append(str(prof.get("name", "")))
		prev_name = str(prof.get("name", ""))
		var is_winner := (i == WINNER_IDX)

		var lip := PanelContainer.new()
		lip.custom_minimum_size = Vector2(CARD_W, 248)
		var face := PanelContainer.new()
		TabletopUITheme.apply_cream_slab(lip, face, 32, 10, 0.28)
		var fsb: StyleBoxFlat = face.get_theme_stylebox("panel")
		fsb.content_margin_left = 18
		fsb.content_margin_right = 18
		fsb.content_margin_top = 18
		fsb.content_margin_bottom = 18
		lip.add_child(face)

		var col := VBoxContainer.new()
		col.alignment = BoxContainer.ALIGNMENT_CENTER
		col.add_theme_constant_override("separation", 10)
		face.add_child(col)

		var av_center := CenterContainer.new()
		col.add_child(av_center)
		var av_lip := PanelContainer.new()
		av_lip.custom_minimum_size = Vector2(92, 96)
		var avlsb := StyleBoxFlat.new()
		avlsb.bg_color = Color(str(prof.get("avatar_hex", "3b82f6"))).darkened(0.35)
		avlsb.set_corner_radius_all(46)
		avlsb.content_margin_bottom = 5
		av_lip.add_theme_stylebox_override("panel", avlsb)
		av_center.add_child(av_lip)

		var av := PanelContainer.new()
		var asb := StyleBoxFlat.new()
		asb.bg_color = Color(str(prof.get("avatar_hex", "3b82f6")))
		asb.border_color = Color(1, 1, 1, 0.40)
		asb.set_border_width_all(2)
		asb.set_corner_radius_all(44)
		av.add_theme_stylebox_override("panel", asb)
		av_lip.add_child(av)

		var init_lbl := Label.new()
		init_lbl.text = str(prof.get("name", "P")).substr(0, 1).to_upper()
		init_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		init_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		init_lbl.add_theme_font_size_override("font_size", 40)
		init_lbl.add_theme_color_override("font_color", Color.WHITE)
		_apply_font(init_lbl, _font_black)
		av.add_child(init_lbl)

		var n_lbl := Label.new()
		n_lbl.text = str(prof.get("name", "Player"))
		n_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		n_lbl.add_theme_font_size_override("font_size", 31)
		n_lbl.add_theme_color_override("font_color", TabletopUITheme.TEXT_DARK)
		_apply_font(n_lbl, _font_black)
		col.add_child(n_lbl)

		var reg_center := CenterContainer.new()
		col.add_child(reg_center)
		var reg_pill := PanelContainer.new()
		var rpsb := StyleBoxFlat.new()
		rpsb.bg_color = Color("e8d8b5")
		rpsb.set_corner_radius_all(12)
		rpsb.content_margin_left = 14
		rpsb.content_margin_right = 14
		rpsb.content_margin_top = 4
		rpsb.content_margin_bottom = 4
		reg_pill.add_theme_stylebox_override("panel", rpsb)
		reg_center.add_child(reg_pill)

		var r_lbl := Label.new()
		r_lbl.text = str(prof.get("region", "GL"))
		r_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		r_lbl.add_theme_font_size_override("font_size", 20)
		r_lbl.add_theme_color_override("font_color", TabletopUITheme.TEXT_BRONZE)
		_apply_font(r_lbl, _font_black)
		reg_pill.add_child(r_lbl)

		_reel_strip.add_child(lip)
		_reel_cards.append({ "lip": lip, "face": face, "idx": i })
		if is_winner:
			_winner_card_lip = lip
			_winner_card_face = face


func _process(delta: float) -> void:
	if not _active:
		return
	_idle_pulse_t += delta
	if _online_dot != null:
		_online_dot.modulate.a = 0.65 + 0.35 * sin(_idle_pulse_t * 5.0)

	if _locked:
		return

	_spin_t += delta
	var dots_count: int = (int(_idle_pulse_t * 3.0) % 3) + 1
	_you_status_lbl.text = "Searching arena" + ".".repeat(dots_count)

	var u: float = clampf(_spin_t / _spin_dur, 0.0, 1.0)
	var ease_u: float = 1.0 - pow(1.0 - u, 3.4)
	_reel_strip.position.x = lerpf(_start_x, _target_x, ease_u)
	_update_card_focus(ease_u)

	var approx_idx := int(roundf(lerpf(1.0, float(WINNER_IDX), ease_u)))
	if approx_idx != _last_tick_idx:
		_last_tick_idx = approx_idx
		_sfx.play_select()
		Haptics.trigger(22, 0.35)

	if u >= 1.0:
		_lock_on_opponent()


func _update_card_focus(ease_u: float) -> void:
	var cur_idx_f: float = lerpf(1.0, float(WINNER_IDX), ease_u)
	for entry in _reel_cards:
		var lip: PanelContainer = entry["lip"]
		var idx: int = int(entry["idx"])
		var dist: float = absf(float(idx) - cur_idx_f)
		var focus_w: float = clampf(1.0 - dist * 0.7, 0.0, 1.0)
		var sc: float = lerpf(0.92, 1.03, focus_w)
		lip.pivot_offset = lip.size * 0.5
		lip.scale = Vector2(sc, sc)
		lip.modulate = Color(1, 1, 1, lerpf(0.68, 1.0, focus_w))


func _lock_on_opponent() -> void:
	_locked = true
	_cancel_btn.disabled = true
	_cancel_btn.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cancel_btn.modulate.a = 0.0
	_reel_strip.position.x = _target_x
	_sfx.play_check()
	Haptics.check()

	var pcol: int = int(_pending_cfg.get("player_color", ChessConstants.WHITE))
	var k_path := ChessConstants.piece_texture_path(ChessConstants.make_piece(pcol, ChessConstants.TYPE_KING))
	if ResourceLoader.exists(k_path):
		_you_side_tex.texture = load(k_path)
	_you_mystery_lbl.visible = false
	_you_side_tex.visible = true

	_you_side_face.pivot_offset = _you_side_face.size * 0.5
	_you_side_face.scale = Vector2(0.7, 0.7)
	var stw := create_tween()
	stw.tween_property(_you_side_face, "scale", Vector2.ONE, 0.24).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

	_title_lbl.text = "MATCH FOUND!"
	_title_lbl.add_theme_color_override("font_color", TabletopUITheme.GOLD_ACCENT)
	_sub_lbl.text = "Entering 1v1 arena..."
	_you_status_lbl.text = "YOU PLAY WHITE" if pcol == ChessConstants.WHITE else "YOU PLAY BLACK"
	_you_status_lbl.add_theme_color_override("font_color", Color("34d399"))
	if _opp_sec_lbl != null:
		_opp_sec_lbl.text = "OPPONENT FOUND!"
		_opp_sec_lbl.add_theme_color_override("font_color", TabletopUITheme.GOLD_ACCENT)
	if _opp_sec_line != null:
		_opp_sec_line.color = Color(1.0, 0.88, 0.45, 0.36)

	# Fade non-winning adjacent cards cleanly back so the matched opponent pops immediately
	for entry in _reel_cards:
		var card_lip: PanelContainer = entry["lip"]
		if int(entry["idx"]) != WINNER_IDX:
			card_lip.pivot_offset = card_lip.size * 0.5
			card_lip.scale = Vector2(0.86, 0.86)
			card_lip.modulate = Color(0.82, 0.86, 0.94, 0.30)

	# Illuminate center spotlight frame & matched opponent slab in glowing gold
	var tf_sb: StyleBoxFlat = _target_frame.get_theme_stylebox("panel").duplicate()
	tf_sb.bg_color = Color(1.0, 0.84, 0.25, 0.20)
	tf_sb.border_color = TabletopUITheme.GOLD_ACCENT
	tf_sb.set_border_width_all(4)
	_target_frame.add_theme_stylebox_override("panel", tf_sb)
	_target_frame.modulate = Color.WHITE

	if _winner_card_lip != null:
		_winner_card_lip.modulate = Color.WHITE
		var wlip_sb: StyleBoxFlat = _winner_card_lip.get_theme_stylebox("panel").duplicate()
		wlip_sb.bg_color = TabletopUITheme.GOLD_LIP
		wlip_sb.shadow_color = Color(1.0, 0.84, 0.26, 0.48)
		wlip_sb.shadow_size = 28
		_winner_card_lip.add_theme_stylebox_override("panel", wlip_sb)
		_winner_card_lip.pivot_offset = _winner_card_lip.size * 0.5
		var ctw := create_tween()
		ctw.tween_property(_winner_card_lip, "scale", Vector2(1.08, 1.08), 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if _winner_card_face != null:
		var wsb: StyleBoxFlat = _winner_card_face.get_theme_stylebox("panel").duplicate()
		wsb.bg_color = Color("fff9e4")
		wsb.border_color = TabletopUITheme.GOLD_ACCENT
		wsb.set_border_width_all(6)
		_winner_card_face.add_theme_stylebox_override("panel", wsb)

	# Exploding VS shockwave & crisp gold flash
	_flash_rect.color = Color(1.0, 0.94, 0.72, 0.28)
	var ftw := create_tween().set_parallel(true)
	ftw.tween_property(_flash_rect, "color:a", 0.0, 0.18)
	_vs_wrap.pivot_offset = _vs_wrap.size * 0.5
	ftw.tween_property(_vs_wrap, "scale", Vector2(1.26, 1.26), 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_vs_ring.pivot_offset = _vs_ring.size * 0.5
	_vs_ring.scale = Vector2(0.8, 0.8)
	_vs_ring.modulate.a = 0.95
	ftw.tween_property(_vs_ring, "scale", Vector2(2.1, 2.1), 0.42).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	ftw.tween_property(_vs_ring, "modulate:a", 0.0, 0.42)
	ftw.chain().tween_property(_vs_wrap, "scale", Vector2.ONE, 0.18)

	var gen: int = _search_gen
	var launch_tmr := get_tree().create_timer(1.25)
	launch_tmr.timeout.connect(func():
		if _active and gen == _search_gen:
			_active = false
			visible = false
			SaveManager.set_arena_pending_match(_pending_cfg)
			match_ready.emit(_pending_cfg)
	)


func snap_preview_for_capture(locked_state: bool) -> void:
	## Deterministic visual state helper used for OpenGL screenshot verification.
	if locked_state:
		_spin_t = _spin_dur
		_align_reel_bounds()
		_lock_on_opponent()
	else:
		_spin_t = _spin_dur * 0.42
		_align_reel_bounds()
		var u := clampf(_spin_t / _spin_dur, 0.0, 1.0)
		var ease_u := 1.0 - pow(1.0 - u, 3.4)
		_reel_strip.position.x = lerpf(_start_x, _target_x, ease_u)
		_update_card_focus(ease_u)


func cancel() -> void:
	if not _active or _locked:
		return
	_sfx.play_ui_tap()
	_search_gen += 1
	_active = false
	visible = false
	cancelled.emit()
