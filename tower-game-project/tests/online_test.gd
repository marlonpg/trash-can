## End-to-end test against a running tower server (server/README.md):
##   godot --headless --path . -s res://tests/online_test.gd -- 127.0.0.1:7777
## The game logs in as a new hero; a second player (a bare online session) logs in too.
## Checks they see each other walk, a cheat teleport is corrected, the gate takes the hero out
## of the camp, and the character comes back from the server on the next login.
## Floor 1 is run by the server: the layout and its monsters come from it, our swings kill ants
## there (XP from the server), the ants bite back, a potion heals, the stairs stay locked.
## Server authority: loot is rolled by the server and taken through it, the trader's goods are
## the server's, and a character changed on the phone (gold) is NOT what the server keeps.
extends SceneTree

const Online := preload("res://scripts/net/online.gd")
const TEST_SAVE := "user://online_test_save.json"

var main: Node
var failures := 0
var host := "127.0.0.1:7777"


func check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		host = a
	OS.set_environment("TOWER_SAVE_PATH", TEST_SAVE)
	main = load("res://scenes/main.tscn").instantiate()
	get_root().add_child(main)
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


## Waits until cond() is true (up to `secs`).
func _until(cond: Callable, secs := 5.0) -> bool:
	var end := Time.get_ticks_msec() + int(secs * 1000)
	while Time.get_ticks_msec() < end:
		if cond.call():
			return true
		await process_frame
	return cond.call()


## Floor 1, run by the server.
func _floor_one() -> void:
	check(await _until(func(): return main.net_floor and main.floor_num == 1), "floor 1 comes from the server")
	check(main._net_mobs.size() == 55 and main._guardian != null and main._guardian.net_id >= 0,
		"its 54 bullet ants and Tityus are the server's (%d)" % main._net_mobs.size())
	check(main._forest.blobs.size() > 150, "the forest is built from the server's plan (%d trees and bushes)" % main._forest.blobs.size())
	var refused := [""]
	main.online.tower_refused.connect(func(m): refused[0] = m)
	main.online.enter_tower(2)
	check(await _until(func(): return refused[0] != ""), "the stairs stay locked without the key (%s)" % refused[0])
	main._transitioning = false

	# walk to the nearest ant (around the forest, like a monster would) and fight
	var corrections := [0]
	main.online.corrected.connect(func(_p): corrections[0] += 1)
	var xp_before: int = main.state.xp + main.state.level * 100000
	var kills := [0]
	var hurt := [false]
	main.player.health_changed.connect(func(hp, mx): hurt[0] = hurt[0] or hp < mx - 0.5)
	var dropped := [0]
	var picked := [0]
	main.online.floor_events.connect(func(list):
		for ev in list:
			if ev.get("k", "") == "drop":
				dropped[0] += 1)
	main.online.char_changed.connect(func(_s, _st, res):
		if res.get("op", "") == "pick" and res.get("ok", false):
			picked[0] += 1)
	var end := Time.get_ticks_msec() + 90000
	var skip := {}  # monsters our simple walker couldn't reach (stuck in the forest)
	var last_pos: Vector3 = main.player.global_position
	var still := 0
	var chasing = null
	while Time.get_ticks_msec() < end and (kills[0] == 0 or not hurt[0] or dropped[0] == 0) and not main.player.dead:
		var target = null
		for e in main._net_mobs.values():
			if is_instance_valid(e) and not e.dead and e != main._guardian and not skip.has(e) and (target == null
					or e.global_position.distance_to(main.player.global_position) < target.global_position.distance_to(main.player.global_position)):
				target = e
		if target == null:
			break
		var to: Vector3 = target.global_position - main.player.global_position
		to.y = 0
		if target != chasing:
			chasing = target
			still = 0
		if to.length() > 1.6 and main.player.global_position.distance_to(last_pos) < 0.02:
			still += 1
			if still > 120:  # 2 s without moving: try another one
				skip[target] = true
				still = 0
		else:
			still = 0
		last_pos = main.player.global_position
		if to.length() > 1.6:
			main._forest.update_flow(target.global_position)
			var d: Vector3 = main._forest.flow_dir(main.player.global_position)
			if d == Vector3.ZERO or main.FX.los(main.player, main.player.global_position, target.global_position):
				d = to.normalized()
			var mv := d.rotated(Vector3.UP, -main.FX.CAM_YAW)
			main.hud.touch.move_vector = Vector2(mv.x, mv.z)
			main.hud.touch.attack_held = false
		else:
			main.hud.touch.move_vector = Vector2.ZERO
			main.hud.touch.attack_held = true
		await physics_frame
		kills[0] = 55 - main._net_mobs.size()
	main.hud.touch.move_vector = Vector2.ZERO
	main.hud.touch.attack_held = false
	var near := 999.0
	for e in main._net_mobs.values():
		if is_instance_valid(e) and not e.dead:
			near = minf(near, e.global_position.distance_to(main.player.global_position))
	print("    (hero at %s, nearest monster %.1f m, hp %.0f/%.0f)" % [main.player.global_position.snapped(Vector3(0.1, 0.1, 0.1)), near, main.player.hp, main.player.max_hp])
	check(corrections[0] == 0, "the server agrees with every step through its forest (%d corrected)" % corrections[0])
	check(kills[0] > 0, "our swings kill ants on the server (%d killed)" % kills[0])
	check(main.state.xp + main.state.level * 100000 > xp_before, "the server gives the XP")
	check(hurt[0], "the server's ants bite back")
	# a potion: the server takes it from the belt and heals us
	if not main.player.dead and main.state.potions > 0:
		var hp0: float = main.player.hp
		var pots: int = main.state.potions
		if hp0 < main.player.max_hp - 1.0:
			main._use_potion()
			check(await _until(func(): return main.player.hp > hp0 + 1.0, 3.0), "a potion heals (the server's numbers)")
			check(await _until(func(): return main.state.potions == pots - 1, 3.0), "the server took the potion from the belt")
	# loot: rolled by the server, lying where the ants fell; walk to it and take it
	check(dropped[0] > 0, "the server rolled the loot (%d drops)" % dropped[0])
	var p = null
	for d in main._net_drops.values():
		if is_instance_valid(d) and (p == null or d.global_position.distance_to(main.player.global_position) < p.global_position.distance_to(main.player.global_position)):
			p = d
	if p != null and not main.player.dead:
		var id: int = p.get_meta("net_id")
		var kind: String = p.kind
		var wealth := func(): return main.state.gold * 1000 + main.state.potions * 100 + main.state.bag.size() * 10 + main.state.bag_used()
		var w0: int = wealth.call()
		var end2 := Time.get_ticks_msec() + 15000
		while Time.get_ticks_msec() < end2 and main._net_drops.has(id) and is_instance_valid(p) and not main.player.dead:
			var to: Vector3 = p.global_position - main.player.global_position
			to.y = 0
			if to.length() > 1.0:
				main._forest.update_flow(p.global_position)
				var d: Vector3 = main._forest.flow_dir(main.player.global_position)
				if d == Vector3.ZERO or main.FX.los(main.player, main.player.global_position, p.global_position):
					d = to.normalized()
				var mv := d.rotated(Vector3.UP, -main.FX.CAM_YAW)
				main.hud.touch.move_vector = Vector2(mv.x, mv.z)
			else:
				main.hud.touch.move_vector = Vector2.ZERO
				if kind in ["item", "jewel"]:
					main._pick_up_loot(p)
			await physics_frame
		main.hud.touch.move_vector = Vector2.ZERO
		check(await _until(func(): return wealth.call() != w0, 3.0), "picking up the %s goes through the server (it's ours now)" % kind)
	check(picked[0] > 0, "the server handed us the loot we took (%d)" % picked[0])


func _run() -> void:
	await _frames(5)
	var tag := str(randi() % 1000000)
	var me := "t" + tag
	var other_name := "u" + tag
	print("online test against %s as %s" % [host, me])

	main.go_online(host, me, "secret1", true)
	check(await _until(func(): return main.online.logged), "the game creates a hero on the server and logs in")
	check(main.state.online, "online, the server owns the character")
	check(await _until(func(): return not main.camp_ui.stock.is_empty() and main.camp_ui.stock[0].has("price")),
		"the river trader's goods and prices come from the server")
	check(main.in_camp, "the hero starts in the camp")

	# a second player
	var other_root := Node3D.new()
	get_root().add_child(other_root)
	var other := Online.new()
	other.heroes_root = other_root
	get_root().add_child(other)
	other.login(host, other_name, "secret1", true)
	check(await _until(func(): return other.logged), "a second player logs in")
	check(await _until(func(): return main.online.remote_count() == 1 and other.remote_count() == 1),
		"each sees the other in the camp")
	var seen = other._remote.get(main.online.hero_id)
	check(seen != null and seen._label.text.begins_with(me), "the other player sees our name over our hero")

	# walk: the other player sees us move
	var start: Vector3 = main.player.global_position
	main.hud.touch.move_vector = Vector2(1, 0)
	await _frames(40)
	main.hud.touch.move_vector = Vector2.ZERO
	await _frames(20)
	var moved: float = main.player.global_position.distance_to(start)
	check(moved > 2.0, "our hero walked %.1f m" % moved)
	check(await _until(func(): return seen.position.distance_to(main.player.global_position) < 0.3, 3.0),
		"the other player sees him where he is (%.2f m off)" % seen.position.distance_to(main.player.global_position))

	# cheat: jump across the camp in one step
	var before: Vector3 = main.player.global_position
	main.player.global_position = Vector3(0, 0, -12)
	check(await _until(func(): return main.player.global_position.distance_to(before) < 0.5, 3.0),
		"a teleport is refused: the server puts him back")

	# the gate: out of the camp for the others
	main._on_gate_chosen(1)
	check(await _until(func(): return other.remote_count() == 0), "taking the tower gate removes him from the camp")
	await _floor_one()
	main.enter_camp()
	check(await _until(func(): return other.remote_count() == 1), "back in the camp, the others see him again")

	# cheat: gold edited on the phone, and an old-style "save" message: the server keeps its own
	var real_gold: int = main.state.gold
	var real_xp: int = main.state.xp
	main.state.gold = 4321
	main.state.save()
	main.online.net.send({"type": "save", "data": {"gold": 999999, "level": 99}})
	main.camp_ui._do_potion()  # the server answers with the real purse
	check(await _until(func(): return main.state.gold != 4321, 3.0), "the server's purse replaces the edited one (gold %d)" % main.state.gold)
	await _frames(10)
	main.online.logout()
	await _frames(10)
	main.state.gold = 0
	main.go_online(host, me, "secret1", false)
	check(await _until(func(): return main.online.logged), "logs in again")
	check(main.state.level < 99 and main.state.gold < 999999 and main.state.gold <= real_gold,
		"the character comes back from the server, not from the phone (gold %d, level %d)" % [main.state.gold, main.state.level])
	check(main.state.xp == real_xp or main.state.level > 1, "the XP the server gave is kept (%d)" % main.state.xp)

	main.go_online(host, me, "wrong-password", false)  # ignored: already logged in
	var bad := Online.new()
	get_root().add_child(bad)
	var err := [""]
	bad.login_failed.connect(func(m): err[0] = m)
	bad.login(host, me, "wrong-password", false)
	check(await _until(func(): return err[0] != ""), "a wrong password is refused (%s)" % err[0])

	other.logout()
	main.online.logout()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	print("ALL ONLINE CHECKS PASSED" if failures == 0 else "%d ONLINE CHECK(S) FAILED" % failures)
	quit(1 if failures else 0)
