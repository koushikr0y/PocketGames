class_name Haptics
extends RefCounted

## Centralized tactile vibration helper for Pocket King.
## Uses PlayUpdatePlugin.vibrate() on Android (VibrationEffect + USAGE_TOUCH) so
## impulses stay crisp from Android 7 through Android 17 even when audio is muted.

static func tap() -> void:
	trigger(28, 0.55)


static func move() -> void:
	trigger(34, 0.68)


static func capture() -> void:
	trigger(48, 0.85)


static func check() -> void:
	trigger(65, 0.95)


static func victory() -> void:
	trigger(80, 1.0)


static func fail() -> void:
	trigger(75, 0.90)


static func trigger(duration_ms: int, amplitude: float = 0.75) -> void:
	if Engine.is_editor_hint() or DisplayServer.get_name() == "headless":
		return
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null:
		var sm := tree.root.get_node_or_null("SaveManager")
		if sm != null and sm.get("haptics_enabled") == false:
			return

	var ms: int = clampi(duration_ms, 20, 400)
	var amp_norm: float = clampf(amplitude, 0.1, 1.0)

	if OS.get_name() == "Android" and Engine.has_singleton("PlayUpdatePlugin"):
		var plugin := Engine.get_singleton("PlayUpdatePlugin")
		if plugin != null and plugin.has_method("vibrate"):
			var amp_byte: int = clampi(int(round(amp_norm * 255.0)), 1, 255)
			plugin.call("vibrate", ms, amp_byte)
			return

	Input.vibrate_handheld(ms, amp_norm)
