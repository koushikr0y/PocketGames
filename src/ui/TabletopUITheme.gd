class_name TabletopUITheme
extends RefCounted

## Shared Tactile 3D UI helpers matching Pocket King's Cream-and-Maple & Obsidian-Gold aesthetic.

const CREAM_FACE := Color("faf1dc")
const CREAM_FACE_WARM := Color("f4e8c8")
const CREAM_LIP := Color("b89861")
const CREAM_BORDER := Color(1.0, 1.0, 1.0, 0.55)

const OBSIDIAN_FACE := Color("1c222e")
const OBSIDIAN_LIP := Color("0d1118")
const OBSIDIAN_DARK_ALT := Color("242b38")
const GOLD_RIM := Color("e5bd57")
const GOLD_ACCENT := Color("ffe074")
const GOLD_LIP := Color("b88218")

const TEXT_DARK := Color("1c222e")
const TEXT_BRONZE := Color("6e5226")
const TEXT_LIGHT_SUB := Color("cbd5e1")


static func apply_cream_slab(
	outer_lip: PanelContainer,
	face: PanelContainer,
	corner_r: int = 30,
	lip_px: int = 10,
	shadow_alpha: float = 0.28
) -> void:
	var lsb := StyleBoxFlat.new()
	lsb.bg_color = CREAM_LIP
	lsb.set_corner_radius_all(corner_r)
	lsb.content_margin_bottom = lip_px
	if shadow_alpha > 0.0:
		lsb.shadow_color = Color(0.0, 0.0, 0.0, shadow_alpha)
		lsb.shadow_size = 20
		lsb.shadow_offset = Vector2(0, 10)
	outer_lip.add_theme_stylebox_override("panel", lsb)

	var fsb := StyleBoxFlat.new()
	fsb.bg_color = CREAM_FACE
	fsb.border_color = CREAM_BORDER
	fsb.set_border_width_all(2)
	fsb.set_corner_radius_all(maxi(8, corner_r - 2))
	face.add_theme_stylebox_override("panel", fsb)


static func apply_obsidian_slab(
	outer_lip: PanelContainer,
	face: PanelContainer,
	border_col: Color = GOLD_RIM,
	corner_r: int = 30,
	lip_px: int = 10,
	shadow_alpha: float = 0.34
) -> void:
	var lsb := StyleBoxFlat.new()
	lsb.bg_color = OBSIDIAN_LIP
	lsb.set_corner_radius_all(corner_r)
	lsb.content_margin_bottom = lip_px
	if shadow_alpha > 0.0:
		lsb.shadow_color = Color(0.0, 0.0, 0.0, shadow_alpha)
		lsb.shadow_size = 22
		lsb.shadow_offset = Vector2(0, 10)
	outer_lip.add_theme_stylebox_override("panel", lsb)

	var fsb := StyleBoxFlat.new()
	fsb.bg_color = OBSIDIAN_FACE
	fsb.border_color = border_col
	fsb.set_border_width_all(3)
	fsb.set_corner_radius_all(maxi(8, corner_r - 2))
	face.add_theme_stylebox_override("panel", fsb)


static func make_3d_panel_style(
	bg_col: Color,
	lip_col: Color,
	corner_r: int = 22,
	lip_px: int = 6,
	border_col: Color = Color(1, 1, 1, 0.14)
) -> Dictionary:
	## Returns { "lip": StyleBoxFlat, "face": StyleBoxFlat } for two-layer containers.
	var lsb := StyleBoxFlat.new()
	lsb.bg_color = lip_col
	lsb.set_corner_radius_all(corner_r)
	lsb.content_margin_bottom = lip_px
	lsb.shadow_color = Color(0.0, 0.0, 0.0, 0.24)
	lsb.shadow_size = 12
	lsb.shadow_offset = Vector2(0, 6)

	var fsb := StyleBoxFlat.new()
	fsb.bg_color = bg_col
	fsb.border_color = border_col
	fsb.set_border_width_all(2)
	fsb.set_corner_radius_all(maxi(6, corner_r - 2))
	return { "lip": lsb, "face": fsb }


static func create_3d_button(
	text: String,
	face_col: Color,
	lip_col: Color,
	text_col: Color,
	font: Font = null,
	font_size: int = 28,
	height: float = 88.0,
	corner_r: int = 24,
	lip_px: int = 7,
	border_col: Color = Color(1, 1, 1, 0.16)
) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.focus_mode = Control.FOCUS_NONE
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.custom_minimum_size = Vector2(0, height)
	btn.add_theme_font_size_override("font_size", font_size)
	btn.add_theme_color_override("font_color", text_col)
	btn.add_theme_color_override("font_hover_color", text_col)
	btn.add_theme_color_override("font_pressed_color", text_col)
	btn.add_theme_color_override("font_disabled_color", Color(text_col.r, text_col.g, text_col.b, 0.55))
	if font != null:
		btn.add_theme_font_override("font", font)

	var norm := StyleBoxFlat.new()
	norm.bg_color = face_col
	norm.border_color = border_col
	norm.set_border_width_all(2)
	norm.set_corner_radius_all(corner_r)
	norm.shadow_color = lip_col
	norm.shadow_size = 0
	norm.shadow_offset = Vector2(0, lip_px)
	norm.content_margin_left = 18
	norm.content_margin_right = 18
	norm.content_margin_top = 8
	norm.content_margin_bottom = 8
	btn.add_theme_stylebox_override("normal", norm)

	var hov := norm.duplicate()
	hov.bg_color = face_col.lightened(0.06)
	btn.add_theme_stylebox_override("hover", hov)

	var prs := norm.duplicate()
	prs.bg_color = face_col.darkened(0.04)
	prs.shadow_offset = Vector2(0, 2)
	prs.content_margin_top = 8 + maxi(0, lip_px - 2)
	prs.content_margin_bottom = 8 - mini(4, maxi(0, lip_px - 4))
	btn.add_theme_stylebox_override("pressed", prs)

	var dis := norm.duplicate()
	dis.bg_color = face_col.darkened(0.15)
	dis.bg_color.a = 0.65
	dis.shadow_offset = Vector2(0, 3)
	btn.add_theme_stylebox_override("disabled", dis)

	btn.resized.connect(func(): btn.pivot_offset = btn.size * 0.5)
	btn.button_down.connect(func():
		if not btn.disabled:
			Haptics.tap()
			btn.pivot_offset = btn.size * 0.5
			var tw := btn.create_tween()
			tw.tween_property(btn, "scale", Vector2(0.965, 0.945), 0.06).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	)
	btn.button_up.connect(func():
		btn.pivot_offset = btn.size * 0.5
		var tw := btn.create_tween()
		tw.tween_property(btn, "scale", Vector2.ONE, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	)
	return btn


static func pop_control(ctrl: Control, peak_scale: float = 1.12) -> void:
	if ctrl == null or not is_instance_valid(ctrl):
		return
	ctrl.pivot_offset = ctrl.size * 0.5
	var tw := ctrl.create_tween()
	tw.tween_property(ctrl, "scale", Vector2(peak_scale, peak_scale), 0.07).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(ctrl, "scale", Vector2.ONE, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


static func make_tactile_pill(
	caption: String,
	value_txt: String,
	font_bold: Font = null,
	font_black: Font = null,
	cream_mode: bool = false,
	val_col: Color = Color.WHITE
) -> Dictionary:
	## Tactile 3D-lipped HUD stat pill returning { "lip", "face", "cap_lbl", "val_lbl" }.
	var bg := CREAM_FACE if cream_mode else OBSIDIAN_FACE
	var lip := CREAM_LIP if cream_mode else OBSIDIAN_LIP
	var border := CREAM_BORDER if cream_mode else Color(0.898, 0.741, 0.341, 0.42)
	var cap_col := TEXT_BRONZE if cream_mode else TEXT_LIGHT_SUB
	var resolved_val_col := TEXT_DARK if (cream_mode and val_col == Color.WHITE) else val_col

	var lip_p := PanelContainer.new()
	var lsb := StyleBoxFlat.new()
	lsb.bg_color = lip
	lsb.set_corner_radius_all(22)
	lsb.content_margin_bottom = 5
	lsb.shadow_color = Color(0.0, 0.0, 0.0, 0.22)
	lsb.shadow_size = 10
	lsb.shadow_offset = Vector2(0, 4)
	lip_p.add_theme_stylebox_override("panel", lsb)

	var face_p := PanelContainer.new()
	var fsb := StyleBoxFlat.new()
	fsb.bg_color = bg
	fsb.border_color = border
	fsb.set_border_width_all(2)
	fsb.set_corner_radius_all(20)
	fsb.content_margin_left = 22
	fsb.content_margin_right = 22
	fsb.content_margin_top = 8
	fsb.content_margin_bottom = 8
	face_p.add_theme_stylebox_override("panel", fsb)
	lip_p.add_child(face_p)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 10)
	hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	face_p.add_child(hbox)

	var cap_lbl: Label = null
	if not caption.is_empty():
		cap_lbl = Label.new()
		cap_lbl.text = caption
		cap_lbl.add_theme_font_size_override("font_size", 22)
		cap_lbl.add_theme_color_override("font_color", cap_col)
		if font_bold != null:
			cap_lbl.add_theme_font_override("font", font_bold)
		hbox.add_child(cap_lbl)

	var val_lbl := Label.new()
	val_lbl.text = value_txt
	val_lbl.add_theme_font_size_override("font_size", 28)
	val_lbl.add_theme_color_override("font_color", resolved_val_col)
	if font_black != null:
		val_lbl.add_theme_font_override("font", font_black)
	elif font_bold != null:
		val_lbl.add_theme_font_override("font", font_bold)
	hbox.add_child(val_lbl)

	return { "panel": lip_p, "face": face_p, "cap_lbl": cap_lbl, "val_lbl": val_lbl }
