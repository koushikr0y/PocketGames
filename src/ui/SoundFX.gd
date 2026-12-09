class_name SoundFX
extends Node

## Lightweight procedural sound synthesizer (no external audio assets required).

var _player: AudioStreamPlayer
var _snd_move: AudioStreamWAV
var _snd_capture: AudioStreamWAV
var _snd_check: AudioStreamWAV
var _snd_win: AudioStreamWAV
var _snd_fail: AudioStreamWAV


func _ready() -> void:
	_player = AudioStreamPlayer.new()
	add_child(_player)
	_snd_move = _make_tone(320.0, 180.0, 0.07, 0.25)
	_snd_capture = _make_tone(220.0, 110.0, 0.10, 0.35)
	_snd_check = _make_tone(540.0, 680.0, 0.14, 0.30)
	_snd_win = _make_chord([523.25, 659.25, 783.99], 0.35, 0.28)
	_snd_fail = _make_tone(240.0, 140.0, 0.24, 0.28)


func play_move() -> void:
	_play(_snd_move)


func play_capture() -> void:
	_play(_snd_capture)


func play_check() -> void:
	_play(_snd_check)


func play_win() -> void:
	_play(_snd_win)


func play_fail() -> void:
	_play(_snd_fail)


func _play(stream: AudioStreamWAV) -> void:
	if not SaveManager.sound_enabled or stream == null:
		return
	_player.stream = stream
	_player.play()


func _make_tone(f0: float, f1: float, duration: float, volume: float) -> AudioStreamWAV:
	var rate: int = 22050
	var samples: int = int(duration * float(rate))
	var pcm := PackedByteArray()
	pcm.resize(samples * 2)
	var phase: float = 0.0
	for i in range(samples):
		var t: float = float(i) / float(samples)
		var freq: float = lerpf(f0, f1, t)
		phase += TAU * freq / float(rate)
		var env: float = (1.0 - t) * (1.0 - t)
		var val: int = clampi(int(sin(phase) * env * volume * 32767.0), -32767, 32767)
		pcm[i * 2] = val & 0xFF
		pcm[i * 2 + 1] = (val >> 8) & 0xFF

	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.data = pcm
	return wav


func _make_chord(freqs: Array[float], duration: float, volume: float) -> AudioStreamWAV:
	var rate: int = 22050
	var samples: int = int(duration * float(rate))
	var pcm := PackedByteArray()
	pcm.resize(samples * 2)
	for i in range(samples):
		var t: float = float(i) / float(samples)
		var env: float = (1.0 - t)
		var sum: float = 0.0
		for idx in range(freqs.size()):
			var stagger: float = float(idx) * 0.12
			if t >= stagger:
				var lt: float = (t - stagger) / maxf(0.01, 1.0 - stagger)
				sum += sin(TAU * freqs[idx] * (float(i) / float(rate))) * (1.0 - lt * 0.6)
		var val: int = clampi(int((sum / float(freqs.size())) * env * volume * 32767.0), -32767, 32767)
		pcm[i * 2] = val & 0xFF
		pcm[i * 2 + 1] = (val >> 8) & 0xFF

	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.data = pcm
	return wav
