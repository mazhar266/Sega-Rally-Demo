class_name RallyAudio
extends Node
## Optional engine and surface audio (port of RallyAudio in src/audio.js). Starts muted like the
## browser version; the loops the exporter baked from the WebAudio voice definitions are shaped by
## bus effects into the same engine drone and gravel / splash noise.

const MASTER_GAIN := 0.22
const ENGINE_GAIN := 0.25

var enabled := false

var _engine: AudioStreamPlayer
var _noise: AudioStreamPlayer
var _pops: AudioStreamPlayer
var _engine_filter: AudioEffectLowPassFilter
var _noise_filter: AudioEffectBandLimitFilter
var _engine_gain: AudioEffectAmplify
var _noise_gain: AudioEffectAmplify
var _pop_streams: Array[AudioStream] = []
var _rpm := 0.12
var _noise_level := 0.0
var _noise_cutoff := 750.0


func _ready() -> void:
	_engine_filter = AudioEffectLowPassFilter.new()
	_engine_filter.cutoff_hz = 220.0
	_engine_gain = AudioEffectAmplify.new()
	_engine_gain.volume_db = linear_to_db(ENGINE_GAIN)
	var engine_bus := _add_bus("Engine", [_engine_filter, _engine_gain])

	# WebAudio band-pass with Q = 1 around 750 Hz
	_noise_filter = AudioEffectBandLimitFilter.new()
	_noise_filter.cutoff_hz = 750.0
	_noise_gain = AudioEffectAmplify.new()
	_noise_gain.volume_db = -60.0
	var noise_bus := _add_bus("Noise", [_noise_filter, _noise_gain])

	_engine = _player(_loop("res://assets/audio/engine_loop.wav"), engine_bus)
	_noise = _player(_loop("res://assets/audio/noise_loop.wav"), noise_bus)
	_pops = _player(null, 0)
	_pops.max_polyphony = 4
	_pops.volume_db = linear_to_db(0.6)
	for i in 4:
		_pop_streams.append(load("res://assets/audio/pop_%d.wav" % i))
	AudioServer.set_bus_mute(0, true)


func _add_bus(bus_name: String, effects: Array) -> int:
	AudioServer.add_bus()
	var index := AudioServer.bus_count - 1
	AudioServer.set_bus_name(index, bus_name)
	AudioServer.set_bus_send(index, "Master")
	for effect in effects:
		AudioServer.add_bus_effect(index, effect)
	return index


func _player(stream: AudioStream, bus: int) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.stream = stream
	player.bus = AudioServer.get_bus_name(bus)
	add_child(player)
	return player


func _loop(path: String) -> AudioStreamWAV:
	var stream: AudioStreamWAV = load(path)
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_begin = 0
	stream.loop_end = stream.data.size() / 2   # 16-bit mono
	return stream


func toggle(state: bool) -> void:
	enabled = state
	if state:
		AudioServer.set_bus_volume_linear(0, MASTER_GAIN)
		AudioServer.set_bus_mute(0, false)
		if not _engine.playing:
			_engine.play()
			_noise.play()
	else:
		AudioServer.set_bus_mute(0, true)


## Exhaust backfire pop
func pop() -> void:
	if not enabled:
		return
	_pops.stream = _pop_streams[randi() % _pop_streams.size()]
	_pops.play()


func update_audio(stats: Dictionary, dt: float) -> void:
	if not enabled:
		return
	var speed: float = stats.total_speed
	var rpm := clampf(speed / 32.0 + (0.35 if stats.throttle > 0.0 else 0.0), 0.12, 1.4)
	var wet: bool = stats.max_water > 0.02
	var splash_or_slide := clampf((speed * 0.045 if wet else 0.0) + stats.slip_ratio * 0.25 + speed * 0.012, 0.0, 0.45)
	# the web version eased every parameter with a 40-50 ms time constant
	var k := 1.0 - exp(-dt / 0.045)
	_rpm = lerpf(_rpm, rpm, k)
	_noise_level = lerpf(_noise_level, splash_or_slide, k)
	_noise_cutoff = lerpf(_noise_cutoff, 1500.0 if wet else 750.0, k)
	_engine.pitch_scale = (42.0 + _rpm * 86.0) / 100.0
	_engine_filter.cutoff_hz = 220.0 + _rpm * 520.0
	_noise_filter.cutoff_hz = _noise_cutoff
	_noise_gain.volume_db = linear_to_db(maxf(_noise_level, 0.0005))
