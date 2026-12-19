## The online session: logs in to the Java tower server, sends where our hero is, and draws the
## other players. Owned by main.gd (main.online), only while playing online.
##
## Phase 1 (now): the server keeps accounts and characters (MySQL) and runs the shared camp;
## the phone moves our hero and the server checks every step. The climbs still run on the
## phone (each climb is a private zone on the server); phase 2 moves floors, monsters, combat
## and loot to the server, phase 3 the item rules (shop, upgrades, vault).
extends Node

const NetClient := preload("res://scripts/net/net_client.gd")
const RemoteHero := preload("res://scripts/net/remote_hero.gd")

signal logged_in(save: Variant, pos: Vector3)
signal login_failed(message: String)
signal lost(reason: String)
## The server put our hero somewhere else (a refused step, or a zone change).
signal corrected(pos: Vector3)

const SEND_EVERY := 1.0 / 15.0  # position reports per second while moving

var net := NetClient.new()
var hero_id := -1
var hero_name := ""
var logged := false
## Other players' heroes are added under this node (main gives it).
var heroes_root: Node3D

var _remote := {}  # hero id -> RemoteHero
var _send_t := 0.0
var _last_sent := {}
var _pending_login := {}
var _kick_reason := ""


func _init() -> void:
	net.connected.connect(_on_connected)
	net.disconnected.connect(_on_disconnected)
	net.message.connect(_on_message)


func _process(delta: float) -> void:
	net.poll(delta)
	_send_t += delta


## host may be "name" or "name:port".
func login(host: String, username: String, password: String, register: bool) -> void:
	var port := NetClient.DEFAULT_PORT
	var h := host.strip_edges()
	if h.contains(":"):
		port = int(h.get_slice(":", 1))
		h = h.get_slice(":", 0)
	_pending_login = {"type": "register" if register else "login", "protocol": NetClient.PROTOCOL,
		"username": username.strip_edges(), "password": password}
	_kick_reason = ""
	if net.connect_to(h, port) != OK:
		login_failed.emit("Bad server address.")


func logout() -> void:
	logged = false
	net.close()
	clear_heroes()


func ping_ms() -> int:
	return int(net.rtt_ms)


## Called every physics frame: reports our hero's position, at most 15 times a second and
## only when something changed.
func report(pos: Vector3, facing: Vector3, moving: bool) -> void:
	if not logged or _send_t < SEND_EVERY:
		return
	var now := {"x": snappedf(pos.x, 0.01), "z": snappedf(pos.z, 0.01), "m": moving}
	if now == _last_sent:
		return
	_send_t = 0.0
	_last_sent = now
	net.send({"type": "move", "x": now["x"], "z": now["z"],
		"fx": snappedf(facing.x, 0.01), "fz": snappedf(facing.z, 0.01), "m": moving})


func enter_camp() -> void:
	if logged:
		net.send({"type": "zone", "zone": "camp"})


func enter_tower(floor_num: int) -> void:
	if logged:
		clear_heroes()
		net.send({"type": "zone", "zone": "tower", "floor": floor_num})


## The character, as the game saves it (GameState.to_dict).
func save(data: Dictionary) -> void:
	if logged:
		net.send({"type": "save", "data": data})


func clear_heroes() -> void:
	for h in _remote.values():
		h.queue_free()
	_remote.clear()


func remote_count() -> int:
	return _remote.size()


# ------------------------------------------------------------------ messages

func _on_connected() -> void:
	net.send(_pending_login)
	_pending_login = {}


func _on_disconnected() -> void:
	var was := logged
	logged = false
	clear_heroes()
	if was:
		lost.emit(_kick_reason if _kick_reason != "" else "Connection to the server lost.")


func _on_message(m: Dictionary) -> void:
	match m.get("type", ""):
		"welcome":
			hero_id = int(m["id"])
			hero_name = str(m["name"])
			logged = true
			_last_sent = {}
			logged_in.emit(m.get("save"), Vector3(float(m["x"]), 0, float(m["z"])))
		"error":
			if not logged:
				net.close()
			login_failed.emit(str(m.get("message", "Error")))
		"kicked":
			_kick_reason = str(m.get("reason", "Disconnected."))
			net.close()
		"state":
			_on_state(m)
		"correct":
			_last_sent = {}
			corrected.emit(Vector3(float(m["x"]), 0, float(m["z"])))
		"zone":
			_last_sent = {}
			if m.get("zone") == "camp":
				corrected.emit(Vector3(float(m["x"]), 0, float(m["z"])))


func _on_state(m: Dictionary) -> void:
	if heroes_root == null:
		return
	for look in m.get("new", []):
		var id := int(look["id"])
		var h = _remote.get(id)
		if h == null:
			h = RemoteHero.new(id)
			heroes_root.add_child(h)
			_remote[id] = h
		var worn = look.get("worn", {})
		h.set_look(str(look.get("name", "?")), int(look.get("level", 1)), worn if worn is Dictionary else {})
	for p in m.get("h", []):
		var h = _remote.get(int(p[0]))
		if h:
			h.push(Vector3(float(p[1]), 0, float(p[2])), Vector3(float(p[3]), 0, float(p[4])), int(p[5]) == 1)
	for id in m.get("gone", []):
		var h = _remote.get(int(id))
		if h:
			h.queue_free()
			_remote.erase(int(id))
