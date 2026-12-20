## TCP connection to the Java tower server: newline-delimited JSON, like Vampire Raiders.
## Call poll() every frame (online.gd does); messages arrive through the `message` signal.
extends RefCounted

signal connected
signal disconnected
signal message(msg: Dictionary)

## Bumped together with ServerConfig.PROTOCOL on the server.
const PROTOCOL := 3
const DEFAULT_PORT := 7777
const PING_EVERY := 2.0
const HEARTBEAT_EVERY := 5.0
const CONNECT_TIMEOUT := 6.0

var rtt_ms := -1.0  # round trip, from ping/pong
## Testing only: a fake network delay each way (ms), like a phone on Wi-Fi or 4G
## (environment variable TOWER_FAKE_LAG_MS; 0 = off, which is always the case on a phone).
var fake_lag_ms := maxi(0, int(OS.get_environment("TOWER_FAKE_LAG_MS")))
var _out_queue: Array = []  # [due msec, bytes]
var _in_queue: Array = []   # [due msec, message]

var _peer: StreamPeerTCP
var _buffer := PackedByteArray()
var _was_connected := false
var _connecting_for := 0.0
var _ping_t := 0.0
var _beat_t := 0.0


func connect_to(host: String, port := DEFAULT_PORT) -> Error:
	close()
	_peer = StreamPeerTCP.new()
	_buffer.clear()
	_connecting_for = 0.0
	var err := _peer.connect_to_host(host, port)
	if err != OK:
		_peer = null
	return err


func is_online() -> bool:
	return _was_connected and _peer != null


func close() -> void:
	if _peer:
		_peer.disconnect_from_host()
	_peer = null
	if _was_connected:
		_was_connected = false
		disconnected.emit()


func send(msg: Dictionary) -> void:
	if _peer == null or _peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
		return
	var bytes := (JSON.stringify(msg) + "\n").to_utf8_buffer()
	if fake_lag_ms > 0:
		_out_queue.append([Time.get_ticks_msec() + fake_lag_ms, bytes])
		return
	_peer.put_data(bytes)


func poll(delta: float) -> void:
	if _peer == null:
		return
	_peer.poll()
	var status := _peer.get_status()
	if status == StreamPeerTCP.STATUS_CONNECTING:
		_connecting_for += delta
		if _connecting_for > CONNECT_TIMEOUT:
			_fail()
		return
	if status != StreamPeerTCP.STATUS_CONNECTED:
		_fail()
		return
	if not _was_connected:
		_was_connected = true
		_peer.set_no_delay(true)
		connected.emit()
	_ping_t += delta
	if _ping_t >= PING_EVERY:
		_ping_t = 0.0
		send({"type": "ping", "t": Time.get_ticks_msec()})
	_beat_t += delta
	if _beat_t >= HEARTBEAT_EVERY:
		_beat_t = 0.0
		send({"type": "heartbeat"})
	if fake_lag_ms > 0:
		var now := Time.get_ticks_msec()
		while not _out_queue.is_empty() and _out_queue[0][0] <= now:
			_peer.put_data(_out_queue.pop_front()[1])
		while not _in_queue.is_empty() and _in_queue[0][0] <= now and _peer != null:
			_deliver(_in_queue.pop_front()[1])
		if _peer == null:  # a handler closed the connection
			return
	var n := _peer.get_available_bytes()
	if n <= 0:
		return
	var got := _peer.get_data(n)
	if got[0] != OK:
		return
	_buffer.append_array(got[1])
	while true:
		var nl := _buffer.find(10)  # "\n"
		if nl < 0:
			break
		var line := _buffer.slice(0, nl).get_string_from_utf8()
		_buffer = _buffer.slice(nl + 1)
		if line.strip_edges() == "":
			continue
		var data = JSON.parse_string(line)
		if typeof(data) != TYPE_DICTIONARY:
			continue
		if fake_lag_ms > 0:
			_in_queue.append([Time.get_ticks_msec() + fake_lag_ms, data])
			continue
		_deliver(data)
		if _peer == null:  # a handler closed the connection
			return


func _deliver(data: Dictionary) -> void:
	if data.get("type") == "pong":
		rtt_ms = Time.get_ticks_msec() - float(data.get("t", 0))
		return
	message.emit(data)


## Connection lost, refused or timed out.
func _fail() -> void:
	var was := _was_connected
	_peer = null
	_was_connected = false
	if was:
		disconnected.emit()
	else:
		message.emit({"type": "error", "message": "Can't reach the server."})
