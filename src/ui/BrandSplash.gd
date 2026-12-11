class_name BrandSplash
extends ColorRect

## Standalone "intentdev" text-only brand splash scene on pitch #000000.
## Plays the split-slide & cyan glow reveal cleanly before opening `next_scene_path`.

signal finished

const TEX_INTENT := "res://assets/brand/intentdev_intent.png"
const TEX_DEV := "res://assets/brand/intentdev_dev.png"

@export var next_scene_path: String = "res://scenes/Hub.tscn"

var _holder: Control
var _intent_node: Control
var _dev_node: Control
var _intent_target_x: float = 0.0
var _dev_target_x: float = 0.0
var _anim_tween: Tween
var _finishing: bool = false


func _ready() -> void:
	color = Color(0.0, 0.0, 0.0, 1.0)
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP

	_holder = Control.new()
	_holder.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_holder)

	_build_word_nodes()
	resized.connect(_layout_word_nodes)

	# Pre-generate the player's current puzzle on a background worker thread while splash plays
	var lm := get_node_or_null("/root/LevelManager")
	var sm := get_node_or_null("/root/SaveManager")
	if lm != null and sm != null and lm.has_method("prefetch_from"):
		lm.call("prefetch_from", int(sm.get("current_level")))

	_begin_sequence()


func _build_word_nodes() -> void:
	if ResourceLoader.exists(TEX_INTENT) and ResourceLoader.exists(TEX_DEV):
		var tr_in := TextureRect.new()
		tr_in.texture = load(TEX_INTENT)
		tr_in.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr_in.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr_in.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_holder.add_child(tr_in)
		_intent_node = tr_in

		var tr_dv := TextureRect.new()
		tr_dv.texture = load(TEX_DEV)
		tr_dv.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr_dv.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr_dv.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_holder.add_child(tr_dv)
		_dev_node = tr_dv
	else:
		var lbl_in := Label.new()
		lbl_in.text = "intent"
		lbl_in.add_theme_font_size_override("font_size", 96)
		lbl_in.add_theme_color_override("font_color", Color.WHITE)
		_holder.add_child(lbl_in)
		_intent_node = lbl_in

		var lbl_dv := Label.new()
		lbl_dv.text = "dev"
		lbl_dv.add_theme_font_size_override("font_size", 96)
		lbl_dv.add_theme_color_override("font_color", Color("4fd1ff"))
		_holder.add_child(lbl_dv)
		_dev_node = lbl_dv


func _layout_word_nodes() -> void:
	if _holder == null or _intent_node == null or _dev_node == null:
		return
	var vp := size if size.x > 10.0 and size.y > 10.0 else Vector2(1080.0, 1920.0)
	var target_total_w: float = clampf(minf(vp.x, vp.y) * 0.64, 240.0, 680.0)

	if _intent_node is TextureRect and _dev_node is TextureRect:
		var ti: Texture2D = (_intent_node as TextureRect).texture
		var td: Texture2D = (_dev_node as TextureRect).texture
		if ti != null and td != null:
			var raw_overlap: float = 66.0
			var raw_total: float = float(ti.get_width() + td.get_width()) - raw_overlap
			var sc: float = target_total_w / maxf(1.0, raw_total)
			var iw: float = float(ti.get_width()) * sc
			var ih: float = float(ti.get_height()) * sc
			var dw: float = float(td.get_width()) * sc
			var dh: float = float(td.get_height()) * sc
			var ov: float = raw_overlap * sc
			var tot_w: float = iw + dw - ov

			_holder.size = Vector2(tot_w, maxf(ih, dh))
			_holder.position = (vp - _holder.size) * 0.5

			_intent_target_x = 0.0
			_dev_target_x = iw - ov
			_intent_node.size = Vector2(iw, ih)
			_dev_node.size = Vector2(dw, dh)
			_dev_node.pivot_offset = Vector2(dw * 0.5, dh * 0.5)
			if _anim_tween == null:
				_intent_node.position = Vector2(_intent_target_x, 0.0)
				_dev_node.position = Vector2(_dev_target_x, 0.0)
			return

	_holder.size = Vector2(target_total_w, 140.0)
	_holder.position = (vp - _holder.size) * 0.5
	_intent_target_x = 0.0
	_dev_target_x = target_total_w * 0.56
	_intent_node.position = Vector2(_intent_target_x, 0.0)
	_dev_node.position = Vector2(_dev_target_x, 0.0)


func _begin_sequence() -> void:
	# Hide initially, wait 2 rendered frames so Android window layout & first-frame delta settle
	_holder.modulate.a = 0.0
	await get_tree().process_frame
	await get_tree().process_frame
	if not is_inside_tree() or _finishing:
		return
	_play_intro()


func _play_intro() -> void:
	_layout_word_nodes()
	_holder.modulate.a = 1.0
	var vp_w: float = size.x if size.x > 10.0 else 1080.0
	var slide_dist: float = clampf(vp_w * 0.055, 36.0, 72.0)

	_intent_node.position.x = _intent_target_x - slide_dist
	_dev_node.position.x = _dev_target_x + slide_dist
	_intent_node.modulate = Color(1, 1, 1, 0)
	_dev_node.modulate = Color(1, 1, 1, 0)
	_dev_node.scale = Vector2.ONE

	_anim_tween = create_tween()
	# Phase 1: Split-slide & track-tighten reveal (0.62s)
	_anim_tween.set_parallel(true)
	_anim_tween.tween_property(_intent_node, "position:x", _intent_target_x, 0.62).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	_anim_tween.tween_property(_dev_node, "position:x", _dev_target_x, 0.62).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	_anim_tween.tween_property(_intent_node, "modulate:a", 1.0, 0.36).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_anim_tween.tween_property(_dev_node, "modulate:a", 1.0, 0.36).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)

	# Phase 2: Soft cyan glow pulse on `dev` + brief crisp hold
	_anim_tween.chain().set_parallel(true)
	_anim_tween.tween_property(_dev_node, "modulate", Color(1.25, 1.35, 1.45, 1.0), 0.26).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_anim_tween.tween_property(_dev_node, "scale", Vector2(1.05, 1.05), 0.26).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)

	_anim_tween.chain().set_parallel(true)
	_anim_tween.tween_property(_dev_node, "modulate", Color.WHITE, 0.34).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_anim_tween.tween_property(_dev_node, "scale", Vector2.ONE, 0.34).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

	_anim_tween.chain().tween_interval(0.24)
	_anim_tween.chain().tween_callback(_fade_to_game)


func _fade_to_game() -> void:
	if _finishing:
		return
	_finishing = true
	if _anim_tween and _anim_tween.is_valid():
		_anim_tween.kill()
	# Fade wordmark cleanly to pure black #000000 before opening Main.tscn
	var tw := create_tween()
	tw.tween_property(_holder, "modulate:a", 0.0, 0.24).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_callback(_open_next_scene)


func _open_next_scene() -> void:
	finished.emit()
	if next_scene_path != "" and ResourceLoader.exists(next_scene_path):
		var st := get_node_or_null("/root/SceneTransition")
		if st != null:
			st.change_scene(next_scene_path, st.Style.HEX_IRIS, Color.BLACK, 0.0, 0.42)
		else:
			get_tree().change_scene_to_file(next_scene_path)
	else:
		queue_free()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		_fade_to_game()
	elif event is InputEventScreenTouch and event.pressed:
		_fade_to_game()
