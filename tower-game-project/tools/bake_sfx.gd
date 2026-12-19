extends SceneTree
## Bakes the jewel sounds into WAV files (assets/audio/), Mu Online-style magic loot feedback
## (original sounds, made from sines and noise). Baked instead of generated at start-up so a
## phone doesn't spend time synthesizing them. Re-run after changing a sound:
##   godot --headless --path . -s res://tools/bake_sfx.gd
## Then `godot --headless --path . --import`. Juice loads them (scripts/juice.gd).
##
##  - jewel_drop:  a jewel falls on the ground: a glass-bell "ting" with a shimmering
##                 detuned voice and a sprinkle of tiny high glints.
##  - jewel_apply: a jewel works on an item: a rising magical sweep that blooms into a
##                 bright chord, glitter trailing off.
##  - jewel_fail:  an upgrade fails or drops a level: two dull falling tones.
##  - jewel_break: an upgrade destroys the item: a glassy shatter over a low thud.

const RATE := 22050
const OUT := "res://assets/audio/"

var rng := RandomNumberGenerator.new()


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	rng.seed = 7
	_save("jewel_drop.wav", _drop())
	rng.seed = 8
	_save("jewel_apply.wav", _apply())
	rng.seed = 9
	_save("jewel_fail.wav", _fail())
	rng.seed = 10
	_save("jewel_break.wav", _break())
	quit()


## A struck glass bell: inharmonic partials, the high ones dying first.
func _bell(t: float, f: float) -> float:
	if t < 0.0:
		return 0.0
	var ratios := [1.0, 2.32, 4.25, 6.63]
	var amps := [1.0, 0.45, 0.25, 0.12]
	var decays := [4.5, 7.0, 11.0, 16.0]
	var v := 0.0
	for k in ratios.size():
		v += sin(TAU * f * ratios[k] * t) * amps[k] * exp(-t * decays[k])
	return v


## Tiny high pings scattered in time: the "sparkle".
func _glints(count: int, from: float, to: float, f_lo: float, f_hi: float) -> Array:
	var g: Array = []
	for i in count:
		g.append([rng.randf_range(from, to), rng.randf_range(f_lo, f_hi), rng.randf_range(0.5, 1.0)])
	return g


func _glint_sum(glints: Array, t: float, decay := 45.0) -> float:
	var v := 0.0
	for g in glints:
		var dt: float = t - g[0]
		if dt >= 0.0 and dt < 0.2:
			v += sin(TAU * g[1] * dt) * exp(-dt * decay) * g[2]
	return v


func _render(seconds: float, f: Callable) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(int(seconds * RATE))
	var lp := 0.0
	for i in out.size():
		var t := float(i) / RATE
		var n := rng.randf_range(-1.0, 1.0)
		var hp := n - lp  # bright (high-passed) noise
		lp += (n - lp) * 0.2
		out[i] = f.call(t, hp)
	# 3 ms fade at both ends: no clicks
	var fade := int(0.003 * RATE)
	for i in fade:
		out[i] *= float(i) / fade
		out[out.size() - 1 - i] *= float(i) / fade
	return out


func _drop() -> PackedFloat32Array:
	var glints := _glints(14, 0.02, 0.55, 3200.0, 7500.0)
	return _render(1.2, func(t: float, hp: float) -> float:
		var tick := hp * exp(-t * 140.0) * 0.6  # the clink of the impact
		var bell := _bell(t, 1760.0) + _bell(t, 1760.0 * 1.007) * 0.6  # A6, chorused
		var high := _bell(t - 0.045, 2637.0) * 0.35  # a second, higher strike (E7)
		return tick + (bell + high) * 0.22 + _glint_sum(glints, t) * 0.1)


func _apply() -> PackedFloat32Array:
	var glints := _glints(22, 0.25, 1.0, 3000.0, 8000.0)
	var chord := [1047.0, 1319.0, 1568.0, 2093.0]  # C6 E6 G6 C7
	return _render(1.5, func(t: float, hp: float) -> float:
		# rising sweep: a sine gliding up an octave and a half, with airy noise on top
		var sweep := 0.0
		if t < 0.32:
			var k := t / 0.32
			var f := 520.0 * pow(2.0, 1.6 * k)
			sweep = (sin(TAU * f * t) * 0.5 + hp * 0.25) * sin(PI * k) * 0.5
		var bloom := 0.0
		var dt := t - 0.28
		if dt > 0.0:
			var env := minf(1.0, dt / 0.015) * exp(-dt * 2.6)
			for i in chord.size():
				var f: float = chord[i]
				bloom += (sin(TAU * f * dt) + sin(TAU * f * 1.004 * dt) * 0.7) * (1.0 - i * 0.15)
			bloom *= env * 0.11
			bloom += _bell(dt, 2093.0) * 0.12
		return sweep + bloom + _glint_sum(glints, t, 38.0) * 0.08)


func _fail() -> PackedFloat32Array:
	return _render(0.8, func(t: float, hp: float) -> float:
		var thud := (sin(TAU * 110.0 * t) + hp * 0.3) * exp(-t * 18.0) * 0.5
		var v := 0.0
		for s in [[0.0, 466.0], [0.17, 349.0]]:  # B♭4 then F4: a sinking "dun... dun"
			var dt: float = t - s[0]
			if dt >= 0.0:
				v += (sin(TAU * s[1] * dt) + 0.3 * sin(TAU * s[1] * 2.0 * dt)) * minf(1.0, dt / 0.01) * exp(-dt * 6.0)
		return thud + v * 0.3)


func _break() -> PackedFloat32Array:
	var shards := _glints(60, 0.0, 0.35, 2500.0, 9000.0)
	return _render(1.1, func(t: float, hp: float) -> float:
		var crack := hp * exp(-t * 22.0) * 0.7
		var thud := sin(TAU * (90.0 - 40.0 * t) * t) * exp(-t * 9.0) * 0.5
		return crack + thud + _glint_sum(shards, t, 30.0) * 0.12)


func _save(file: String, samples: PackedFloat32Array) -> void:
	var peak := 0.0
	for s in samples:
		peak = maxf(peak, absf(s))
	var gain := 0.9 / peak if peak > 0.9 else 1.0  # never clip
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		data.encode_s16(i * 2, int(clampf(samples[i] * gain, -1.0, 1.0) * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.data = data
	wav.save_to_wav(ProjectSettings.globalize_path(OUT + file))
	print("baked %s: %.2f s, peak %.2f" % [file, samples.size() / float(RATE), peak])
