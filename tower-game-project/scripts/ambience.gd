extends Node
## Procedurally generated horror ambience (no audio files needed):
##  - wind: filtered noise with slow gusts
##  - low drone: two detuned bass tones that slowly breathe
##  - thunder: low rumble, triggered by lightning
##  - heartbeat: plays when the hero is at low HP
## Placeholder until real sound design; keeps the game silent-free from day one.

const MIX_RATE := 22050.0

var heartbeat := false  # set by the game when HP is low

var _player: AudioStreamPlayer
var _playback: AudioStreamGeneratorPlayback
var _t := 0.0
var _wind_lp := 0.0
var _wind_lp2 := 0.0
var _thunder := 0.0
var _thunder_lp := 0.0
var _beat_t := 10.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = MIX_RATE
	gen.buffer_length = 0.25
	_player = AudioStreamPlayer.new()
	_player.stream = gen
	_player.volume_db = -6.0
	add_child(_player)
	_player.play()
	_playback = _player.get_stream_playback()


func thunder(strength := 1.0) -> void:
	_thunder = max(_thunder, strength)


func _process(_delta: float) -> void:
	if _playback == null:
		return
	var frames := _playback.get_frames_available()
	for i in frames:
		_playback.push_frame(Vector2.ONE * _sample())


func _sample() -> float:
	var dt := 1.0 / MIX_RATE
	_t += dt
	# --- wind: double low-passed white noise, gusting slowly
	var noise := _rng.randf_range(-1.0, 1.0)
	_wind_lp += (noise - _wind_lp) * 0.03
	_wind_lp2 += (_wind_lp - _wind_lp2) * 0.05
	var gust := 0.55 + 0.45 * sin(_t * 0.23) * sin(_t * 0.071 + 1.3)
	var wind := _wind_lp2 * 2.2 * gust
	# --- drone: detuned low tones, slow breathing volume
	var breath := 0.6 + 0.4 * sin(_t * 0.17)
	var drone := (sin(TAU * 55.0 * _t) + 0.6 * sin(TAU * 55.7 * _t) + 0.3 * sin(TAU * 82.4 * _t)) * 0.05 * breath
	# --- thunder: heavily low-passed noise burst that decays
	var thunder_s := 0.0
	if _thunder > 0.001:
		_thunder_lp += (_rng.randf_range(-1.0, 1.0) - _thunder_lp) * 0.012
		thunder_s = _thunder_lp * _thunder * 6.0
		_thunder *= 0.99996
	# --- heartbeat: "lub-dub" every 0.9s
	var beat := 0.0
	if heartbeat:
		_beat_t += dt
		if _beat_t > 0.9:
			_beat_t = 0.0
		beat = _thump(_beat_t) + 0.7 * _thump(_beat_t - 0.22)
	return clampf(wind + drone + thunder_s + beat, -1.0, 1.0)


func _thump(t: float) -> float:
	if t < 0.0 or t > 0.18:
		return 0.0
	return sin(TAU * 48.0 * t) * exp(-t * 28.0) * 0.6
