extends SceneTree
## Bakes the procedural horror ambience into WAV files (assets/audio/), so the game only plays
## recordings instead of synthesizing 22 050 samples a second in GDScript (a few ms per frame
## on a phone). Re-run after changing the sound:
##   godot --headless --path . -s res://tools/bake_ambience.gd
## Then `godot --headless --path . --import` (the .import files keep the loop settings).
##
##  - ambience_loop.wav: wind (filtered noise, slow gusts) + a low drone of detuned bass tones
##    that slowly breathes. Every periodic part fits the loop length exactly and the noise is
##    cross-faded at the seam, so it loops without a click.
##  - thunder.wav: a low rumble, played by lightning (volume = strength).
##  - heartbeat.wav: one "lub-dub" (0.9 s), looped at low HP.

const RATE := 11025  # everything here is below 200 Hz
const OUT := "res://assets/audio/"
const LOOP_S := TAU / 0.17  # one slow breath of the drone (~37 s)
const FADE_S := 3.0

var rng := RandomNumberGenerator.new()


func _initialize() -> void:
	rng.seed = 1234
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	_save("ambience_loop.wav", _loop())
	_save("thunder.wav", _thunder())
	_save("heartbeat.wav", _heartbeat())
	quit()


## Frequency rounded so it makes a whole number of cycles in the loop.
func _fit(hz: float) -> float:
	return roundf(hz * LOOP_S) / LOOP_S


func _loop() -> PackedFloat32Array:
	var n := int(LOOP_S * RATE)
	var fade := int(FADE_S * RATE)
	var raw := PackedFloat32Array()
	raw.resize(n + fade)
	var lp := 0.0
	var lp2 := 0.0
	var f1 := _fit(55.0)
	var f2 := _fit(55.7)
	var f3 := _fit(82.4)
	for i in n + fade:
		var t := float(i) / RATE
		var ph := TAU * t / LOOP_S  # one turn per loop
		lp += (rng.randf_range(-1.0, 1.0) - lp) * 0.06
		lp2 += (lp - lp2) * 0.1
		var gust := 0.55 + 0.45 * sin(ph * 2.0) * sin(ph + 1.3)
		var wind := lp2 * 2.2 * gust
		var breath := 0.6 + 0.4 * sin(ph)
		var drone := (sin(TAU * f1 * t) + 0.6 * sin(TAU * f2 * t) + 0.3 * sin(TAU * f3 * t)) * 0.05 * breath
		raw[i] = wind + drone
	# cross-fade the extra tail into the head: sample n-1 then flows into sample 0
	var out := raw.slice(0, n)
	for i in fade:
		var k := float(i) / fade
		out[i] = lerpf(raw[n + i], raw[i], k)
	return out


func _thunder() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var lp := 0.0
	var amp := 1.0
	while amp > 0.005:
		lp += (rng.randf_range(-1.0, 1.0) - lp) * 0.024
		out.append(lp * amp * 6.0)
		amp *= 0.99992
	return out


func _heartbeat() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for i in int(0.9 * RATE):
		var t := float(i) / RATE
		out.append(_thump(t) + 0.7 * _thump(t - 0.22))
	return out


func _thump(t: float) -> float:
	if t < 0.0 or t > 0.18:
		return 0.0
	return sin(TAU * 48.0 * t) * exp(-t * 28.0) * 0.6


func _save(file: String, samples: PackedFloat32Array) -> void:
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		data.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.stereo = false
	wav.data = data
	wav.save_to_wav(ProjectSettings.globalize_path(OUT + file))
	print("baked %s: %.1f s" % [file, samples.size() / float(RATE)])
