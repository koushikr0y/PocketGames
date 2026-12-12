@warning_ignore("integer_division")
class_name SoundFX
extends Node

## Multi-channel procedural audio engine: realistic wooden chess SFX,
## UI/hint/undo chimes, and a seamlessly looping ambient background track.

const SAMPLE_RATE: int = 22050
const SFX_POOL_SIZE: int = 8
const TAIL_GUARD_SAMPLES: int = 512
const MUSIC_VOLUME_DB: float = -16.0

var _sfx_players: Array[AudioStreamPlayer] = []
var _sfx_cursor: int = 0
var _music_player: AudioStreamPlayer
var _music_tween: Tween
var _music_task_id: int = -1

var _snd_select: AudioStreamWAV
var _snd_move: AudioStreamWAV
var _snd_capture: AudioStreamWAV
var _snd_check: AudioStreamWAV
var _snd_hint_1: AudioStreamWAV
var _snd_hint_2: AudioStreamWAV
var _snd_undo: AudioStreamWAV
var _snd_ui_tap: AudioStreamWAV
var _snd_win: AudioStreamWAV
var _snd_fail: AudioStreamWAV


func _ready() -> void:
	for _i in range(SFX_POOL_SIZE):
		var p := AudioStreamPlayer.new()
		add_child(p)
		_sfx_players.append(p)

	_music_player = AudioStreamPlayer.new()
	_music_player.volume_db = -40.0
	add_child(_music_player)

	synthesize_sfx()
	_music_task_id = WorkerThreadPool.add_task(_build_music_async, false, "SynthAmbientMusic")


func _exit_tree() -> void:
	if _music_task_id != -1:
		WorkerThreadPool.wait_for_task_completion(_music_task_id)
		_music_task_id = -1


func synthesize_sfx() -> void:
	_snd_select = _make_wood_hit(540.0, 860.0, 0.038, 0.22, false, 101)
	_snd_move = _make_wood_hit(185.0, 310.0, 0.075, 0.44, false, 202)
	_snd_capture = _make_wood_hit(155.0, 270.0, 0.115, 0.52, true, 303)
	_snd_check = _make_bell_chime([783.99, 1174.66], 0.24, 0.26, 0.04)
	_snd_hint_1 = _make_bell_chime([659.25], 0.19, 0.22, 0.0)
	_snd_hint_2 = _make_bell_chime([659.25, 987.77], 0.25, 0.24, 0.065)
	_snd_undo = _make_sweep(420.0, 230.0, 0.065, 0.22)
	_snd_ui_tap = _make_wood_hit(660.0, 980.0, 0.032, 0.18, false, 404)
	_snd_win = _make_bell_chime([523.25, 659.25, 783.99, 1174.66], 0.56, 0.30, 0.085)
	_snd_fail = _make_bell_chime([261.63, 196.00], 0.34, 0.26, 0.11)


func play_select() -> void:
	_play_sfx(_snd_select, randf_range(0.97, 1.03), -4.0)


func play_move() -> void:
	_play_sfx(_snd_move, randf_range(0.95, 1.05), 0.0)


func play_capture() -> void:
	_play_sfx(_snd_capture, randf_range(0.96, 1.04), 1.0)


func play_check() -> void:
	_play_sfx(_snd_move, 1.0, -2.0)
	_play_sfx(_snd_check, 1.0, -1.0)


func play_hint(stage: int = 1) -> void:
	_play_sfx(_snd_hint_2 if stage >= 2 else _snd_hint_1, 1.0, -2.0)


func play_undo() -> void:
	_play_sfx(_snd_undo, 1.0, -2.0)


func play_merge(tier: int, combo_count: int = 1) -> void:
	_play_sfx(_snd_move, randf_range(0.96, 1.04), -1.0)
	var note_pitch: float = clampf(0.84 + float(tier - 2) * 0.06 + float(maxi(0, combo_count - 1)) * 0.07, 0.80, 1.65)
	_play_sfx(_snd_hint_1, note_pitch, -2.5)
	if tier >= 6 or combo_count >= 2:
		_play_sfx(_snd_hint_2, clampf(note_pitch * 0.92, 0.85, 1.55), -3.0)


func play_ui_tap() -> void:
	_play_sfx(_snd_ui_tap, 1.0, -3.0)


func play_win() -> void:
	_play_sfx(_snd_win, 1.0, 0.0)


func play_fail() -> void:
	_play_sfx(_snd_fail, 1.0, -1.0)


func set_sound_enabled(enabled: bool) -> void:
	if not enabled:
		for p in _sfx_players:
			p.stop()
		if _music_tween and _music_tween.is_valid():
			_music_tween.kill()
		if _music_player != null:
			_music_player.stop()
	else:
		if _music_player != null and _music_player.stream != null:
			_start_music_fade_in()


func _is_sound_enabled() -> bool:
	if not is_inside_tree():
		return true
	var sm := get_node_or_null("/root/SaveManager")
	if sm != null:
		return bool(sm.get("sound_enabled"))
	return true


func _play_sfx(stream: AudioStreamWAV, pitch: float = 1.0, vol_db: float = 0.0) -> void:
	if not _is_sound_enabled() or stream == null or _sfx_players.is_empty():
		return
	var p: AudioStreamPlayer = null
	for cand in _sfx_players:
		if not cand.playing:
			p = cand
			break
	if p == null:
		p = _sfx_players[_sfx_cursor]
		_sfx_cursor = (_sfx_cursor + 1) % _sfx_players.size()
		if p.playing:
			p.stop()
	p.stream = stream
	p.pitch_scale = pitch
	p.volume_db = vol_db
	p.play()


func _build_music_async() -> void:
	var wav := synthesize_ambient_loop()
	call_deferred("_on_music_ready", wav)


func _on_music_ready(wav: AudioStreamWAV) -> void:
	_music_task_id = -1
	if _music_player == null or wav == null:
		return
	_music_player.stream = wav
	if _is_sound_enabled() and is_inside_tree():
		_start_music_fade_in()


func _start_music_fade_in() -> void:
	if _music_player == null or _music_player.stream == null:
		return
	if _music_tween and _music_tween.is_valid():
		_music_tween.kill()
	_music_player.volume_db = -38.0
	if not _music_player.playing:
		_music_player.play()
	_music_tween = create_tween()
	_music_tween.tween_property(_music_player, "volume_db", MUSIC_VOLUME_DB, 0.9)


## Synthesizes a woody percussive impact (noise transient + dual hollow body resonance).
static func _make_wood_hit(
	body_a: float,
	body_b: float,
	duration: float,
	volume: float,
	double_knock: bool,
	noise_seed: int
) -> AudioStreamWAV:
	var samples: int = int(duration * float(SAMPLE_RATE))
	var pcm := PackedByteArray()
	pcm.resize(samples * 2)

	var rng := RandomNumberGenerator.new()
	rng.seed = noise_seed
	var knock2_idx: int = int(0.026 * float(SAMPLE_RATE))
	var lp_noise: float = 0.0

	for i in range(samples):
		var t_sec: float = float(i) / float(SAMPLE_RATE)
		lp_noise = lp_noise * 0.55 + rng.randf_range(-1.0, 1.0) * 0.45

		# Primary impact
		var env_noise: float = exp(-t_sec / 0.0045)
		var env_body: float = exp(-t_sec / 0.016)
		var thump_f: float = lerpf(160.0, 72.0, clampf(t_sec / 0.025, 0.0, 1.0))
		var sig: float = (
			lp_noise * env_noise * 0.55
			+ sin(TAU * body_a * t_sec) * env_body * 0.55
			+ sin(TAU * body_b * t_sec) * exp(-t_sec / 0.010) * 0.35
			+ sin(TAU * thump_f * t_sec) * env_body * 0.45
		)

		# Optional secondary clack for captures
		if double_knock and i >= knock2_idx:
			var t2: float = float(i - knock2_idx) / float(SAMPLE_RATE)
			var env2: float = exp(-t2 / 0.015)
			sig += (
				lp_noise * exp(-t2 / 0.004) * 0.45
				+ sin(TAU * (body_a * 0.86) * t2) * env2 * 0.60
				+ sin(TAU * (body_b * 0.88) * t2) * exp(-t2 / 0.009) * 0.30
			)

		# Smooth 2ms edge fade to prevent clicks
		var edge: float = minf(1.0, float(i) / 44.0) * minf(1.0, float(samples - 1 - i) / 44.0)
		var val: int = clampi(int(sig * edge * volume * 32767.0), -32767, 32767)
		pcm[i * 2] = val & 0xFF
		pcm[i * 2 + 1] = (val >> 8) & 0xFF

	return _wrap_wav(pcm, false, samples)


## Synthesizes warm harmonic bell / marimba arpeggios.
static func _make_bell_chime(
	freqs: Array[float],
	duration: float,
	volume: float,
	stagger_sec: float
) -> AudioStreamWAV:
	var samples: int = int(duration * float(SAMPLE_RATE))
	var pcm := PackedByteArray()
	pcm.resize(samples * 2)

	for i in range(samples):
		var t_sec: float = float(i) / float(SAMPLE_RATE)
		var mix_sum: float = 0.0
		for idx in range(freqs.size()):
			var start_t: float = float(idx) * stagger_sec
			if t_sec < start_t:
				continue
			var lt: float = t_sec - start_t
			var attack: float = clampf(lt / 0.006, 0.0, 1.0)
			var decay: float = exp(-lt / 0.14)
			var f: float = freqs[idx]
			var tone: float = (
				sin(TAU * f * lt) * 0.72
				+ sin(TAU * (f * 2.0) * lt) * exp(-lt / 0.06) * 0.24
				+ sin(TAU * (f * 3.0) * lt) * exp(-lt / 0.03) * 0.08
			)
			mix_sum += tone * attack * decay

		var norm: float = mix_sum / maxf(1.0, sqrt(float(freqs.size())))
		var tail_fade: float = minf(1.0, float(samples - 1 - i) / 220.0)
		var val: int = clampi(int(norm * tail_fade * volume * 32767.0), -32767, 32767)
		pcm[i * 2] = val & 0xFF
		pcm[i * 2 + 1] = (val >> 8) & 0xFF

	return _wrap_wav(pcm, false, samples)


static func _make_sweep(f0: float, f1: float, duration: float, volume: float) -> AudioStreamWAV:
	var samples: int = int(duration * float(SAMPLE_RATE))
	var pcm := PackedByteArray()
	pcm.resize(samples * 2)
	var phase: float = 0.0
	for i in range(samples):
		var t: float = float(i) / float(samples)
		var freq: float = lerpf(f0, f1, t)
		phase += TAU * freq / float(SAMPLE_RATE)
		var env: float = clampf(t / 0.12, 0.0, 1.0) * (1.0 - t) * (1.0 - t)
		var val: int = clampi(int(sin(phase) * env * volume * 32767.0), -32767, 32767)
		pcm[i * 2] = val & 0xFF
		pcm[i * 2 + 1] = (val >> 8) & 0xFF
	return _wrap_wav(pcm, false, samples)


## Synthesizes a 9.6s seamless 4-chord warm ambient pad + soft marimba pulse.
static func synthesize_ambient_loop() -> AudioStreamWAV:
	var loop_sec: float = 9.6
	var bar_sec: float = 2.4
	var samples: int = int(round(loop_sec * float(SAMPLE_RATE)))
	var bar_samples: int = samples / 4
	var pcm := PackedByteArray()
	pcm.resize(samples * 2)

	# 4-bar progression: Fmaj7 -> G6 -> Em7 -> Am9 (warm, non-distracting voicing)
	var chords: Array = [
		[174.61, 220.00, 261.63, 329.63],
		[196.00, 246.94, 293.66, 329.63],
		[164.81, 246.94, 293.66, 392.00],
		[220.00, 261.63, 329.63, 392.00],
	]
	# Snap pad frequencies to exact integer cycles over bar_sec (2.4s) for click-free bar joins
	var snapped_chords: Array = []
	for ch in chords:
		var row: Array[float] = []
		for f in ch:
			row.append(roundf(float(f) * bar_sec) / bar_sec)
		snapped_chords.append(row)

	# Gentle marimba note steps (3 soft plucks per 2.4s bar)
	var arp_indices: Array[int] = [1, 2, 3]
	var step_samples: int = bar_samples / 3

	for i in range(samples):
		var bar_idx: int = mini(3, i / bar_samples)
		var bar_pos: int = i - bar_idx * bar_samples
		var bar_t: float = float(bar_pos) / float(SAMPLE_RATE)
		var ch: Array[float] = snapped_chords[bar_idx]

		# Soft pad envelope smooth at bar edges (120ms crossfade/swell)
		var pad_env: float = clampf(bar_t / 0.25, 0.0, 1.0) * clampf((bar_sec - bar_t) / 0.25, 0.0, 1.0)
		var pad_sum: float = 0.0
		for f in ch:
			pad_sum += sin(TAU * f * bar_t)
		pad_sum = (pad_sum / 4.0) * (0.55 + 0.45 * pad_env) * 0.48

		# Gentle marimba pluck (smoothly fades at step end for click-free joins)
		var step_idx: int = mini(2, bar_pos / step_samples)
		var step_t: float = float(bar_pos - step_idx * step_samples) / float(SAMPLE_RATE)
		var step_dur: float = float(step_samples) / float(SAMPLE_RATE)
		var note_f: float = float(ch[arp_indices[step_idx]]) * 2.0
		var pluck_env: float = clampf(step_t / 0.012, 0.0, 1.0) * clampf((step_dur - step_t) / 0.03, 0.0, 1.0) * exp(-step_t / 0.24)
		var pluck: float = (sin(TAU * note_f * step_t) * 0.8 + sin(TAU * note_f * 2.0 * step_t) * exp(-step_t / 0.08) * 0.2) * pluck_env * 0.22

		var mixed: float = (pad_sum + pluck) * 0.36
		var val: int = clampi(int(mixed * 32767.0), -32767, 32767)
		pcm[i * 2] = val & 0xFF
		pcm[i * 2 + 1] = (val >> 8) & 0xFF

	return _wrap_wav(pcm, true, samples)


static func _wrap_wav(pcm: PackedByteArray, looping: bool, sample_count: int) -> AudioStreamWAV:
	# Append trailing guard frames so Godot's resampler cubic/SIMD lookahead never reads past pcm on mobile AudioTrack
	var padded := PackedByteArray()
	var raw_bytes: int = sample_count * 2
	padded.resize(raw_bytes + TAIL_GUARD_SAMPLES * 2)
	padded.fill(0)
	var copy_len: int = mini(pcm.size(), raw_bytes)
	for i in range(copy_len):
		padded[i] = pcm[i]
	if looping and copy_len >= 64:
		var seam_bytes: int = mini(64, copy_len)
		for j in range(seam_bytes):
			padded[raw_bytes + j] = padded[j]

	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.data = padded
	if looping:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = maxi(1, sample_count - 1)
	return wav
