extends Node
## Horror ambience: wind with slow gusts over a low breathing drone (a seamless 37 s loop),
## thunder when lightning strikes, and a heartbeat at low HP.
## The sounds are procedural but baked to WAV by tools/bake_ambience.gd: synthesizing them live
## in GDScript cost a few ms per frame on phones. Placeholder until real sound design.

const LOOP := preload("res://assets/audio/ambience_loop.wav")
const THUNDER := preload("res://assets/audio/thunder.wav")
const HEARTBEAT := preload("res://assets/audio/heartbeat.wav")
const VOLUME_DB := -6.0

## Set by the game every frame while the hero is at low HP.
var heartbeat := false:
	set(on):
		if on == heartbeat:
			return
		heartbeat = on
		if _beat:
			if on:
				_beat.play()
			else:
				_beat.stop()

var _loop: AudioStreamPlayer
var _thunder: AudioStreamPlayer
var _beat: AudioStreamPlayer


func _ready() -> void:
	_loop = _player(LOOP)
	_loop.play()
	_thunder = _player(THUNDER)
	_beat = _player(HEARTBEAT)


func _player(stream: AudioStream) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.stream = stream
	p.volume_db = VOLUME_DB
	add_child(p)
	return p


## A rumble; strength 0..1 sets how loud.
func thunder(strength := 1.0) -> void:
	_thunder.volume_db = VOLUME_DB + linear_to_db(clampf(strength, 0.05, 1.0))
	_thunder.play()
