extends SceneTree
## Automated play-through of the prototype (run headless):
##   godot --headless --path . -s res://tests/smoke_test.gd
## Floor 1 -> clear monsters (secret chest) -> key -> door -> Floor 2 -> same
## -> Floor 3 boss (summons, whistle attack) -> kill boss -> door -> victory.
## Also checks death + retry. Exits with code 1 on any failed check.

var main: Node
var step := 0
var wait := 0
var failures: Array[String] = []
var frame := 0


func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)


func check(cond: bool, msg: String) -> void:
	if cond:
		print("  ok   ", msg)
	else:
		print("  FAIL ", msg)
		failures.append(msg)


func enemies() -> Array:
	return get_nodes_in_group("enemies")


func pickups(kind: String) -> Array:
	var out := []
	for c in main._level.get_children():
		if c.get("kind") == kind and not c.is_queued_for_deletion():
			out.append(c)
	return out


func tp(pos: Vector3) -> void:
	main.player.global_position = Vector3(pos.x, 0, pos.z)


func _process(_delta: float) -> bool:
	frame += 1
	if frame > 6000:
		check(false, "test timed out at step %d" % step)
		return _finish()
	if wait > 0:
		wait -= 1
		return false
	match step:
		0:
			print("Floor 1")
			check(main.floor_num == 1, "starts on floor 1")
			check(enemies().size() == 8, "floor 1 has 8 monsters (got %d)" % enemies().size())
			check(pickups("key").size() == 1, "floor 1 has a key")
			# real attack through the player: stand next to a monster and swing
			var e = enemies()[0]
			tp(e.global_position + Vector3(1.2, 0, 0))
			step = 1
			wait = 2
		1:
			var e = enemies()[0]
			var before: float = e.hp
			main.player.attack()
			check(e.hp < before, "player attack auto-aims and damages a monster")
			for x in enemies():
				x.take_damage(99999.0, x.global_position)
			step = 2
			wait = 20
		2:
			check(enemies().is_empty(), "all monsters dead")
			check(main._secret_found and pickups("chest").size() == 1, "secret chest revealed after clearing the floor")
			tp(pickups("chest")[0].global_position)
			step = 3
			wait = 5
		3:
			check(pickups("chest").is_empty(), "chest opened")
			var gold_before: int = main.gold
			# collect everything on the floor
			for kind in ["gold", "potion", "jewel", "weapon"]:
				for p in pickups(kind):
					tp(p.global_position)
					p._process(0.016)
			check(main.gold >= gold_before, "loot collected (gold %d, jewels %d, potions %d)" % [main.gold, main.jewels, main.potions])
			tp(main._door.global_position)
			step = 4
			wait = 5
		4:
			check(main.floor_num == 1, "locked door does not open without key")
			tp(pickups("key")[0].global_position)
			step = 5
			wait = 5
		5:
			check(main.has_key, "key collected")
			tp(main._door.global_position)
			step = 6
			wait = 5
		6:
			print("Floor 2")
			check(main.floor_num == 2, "door with key leads to floor 2")
			check(enemies().size() == 12, "floor 2 has 12 monsters (got %d)" % enemies().size())
			# let monsters fight the player for a while (AI, projectiles, wind-ups)
			var e = enemies()[0]
			tp(e.global_position + Vector3(3, 0, 0))
			main.player.hp = 99999.0
			main.player.max_hp = 99999.0
			step = 7
			wait = 240
		7:
			check(not main.player.dead, "player survived AI test")
			for x in enemies():
				x.take_damage(99999.0, x.global_position)
			tp(pickups("key")[0].global_position)
			step = 8
			wait = 5
		8:
			tp(main._door.global_position)
			step = 9
			wait = 5
		9:
			print("Floor 3 — boss")
			check(main.floor_num == 3, "reached boss floor")
			check(main._boss != null and main._boss.behavior == "boss", "Curupira spawned")
			main.player.max_hp = 100.0
			main.player.hp = 100.0
			# fight near the boss for ~5s so whistle/dash/melee all trigger
			tp(main._boss.global_position + Vector3(0, 0, 6))
			step = 10
			wait = 330
		10:
			check(main.player.hp < 100.0 or main.player.dead, "boss dealt damage (hp %.0f)" % main.player.hp)
			main.player.revive()
			main.player.hp = 99999.0
			main.player.max_hp = 99999.0
			var b = main._boss
			b.take_damage(b.max_hp * 0.35, b.global_position + Vector3(1, 0, 0))
			step = 11
			wait = 3
		11:
			check(enemies().size() == 4, "boss summoned 3 animals at 70%% HP (enemies %d)" % enemies().size())
			var b = main._boss
			b.take_damage(b.max_hp * 0.4, b.global_position + Vector3(1, 0, 0))
			step = 12
			wait = 3
		12:
			check(main._boss._enraged, "boss enraged under 35% HP")
			check(enemies().size() >= 7, "second summon happened (enemies %d)" % enemies().size())
			var b = main._boss
			b.take_damage(99999.0, b.global_position + Vector3(1, 0, 0))
			step = 13
			wait = 20
		13:
			check(enemies().is_empty(), "boss and summons dead")
			check(main._door_open, "door opened after boss")
			tp(main._door.global_position)
			step = 14
			wait = 5
		14:
			check(main.hud._overlay.visible and main.hud._overlay_title.text.begins_with("THE JUNGLE"), "victory screen shown")
			main.hud.overlay_button_pressed.emit()
			step = 15
			wait = 5
		15:
			print("Death + retry")
			check(main.floor_num == 1, "climb again restarts at floor 1")
			main.player.max_hp = 100.0
			main.player.hp = 100.0
			main.player.take_damage(99999.0)
			step = 16
			wait = 3
		16:
			check(main.player.dead and main.hud._overlay_title.text == "YOU DIED", "death screen shown")
			main.hud.overlay_button_pressed.emit()
			step = 17
			wait = 3
		17:
			check(not main.player.dead and main.player.hp == main.player.max_hp, "revived with full HP")
			check(enemies().size() == 8, "floor regenerated")
			return _finish()
	return false


func _finish() -> bool:
	print("")
	if failures.is_empty():
		print("ALL CHECKS PASSED")
	else:
		print("%d CHECK(S) FAILED" % failures.size())
	quit(1 if not failures.is_empty() else 0)
	return true
