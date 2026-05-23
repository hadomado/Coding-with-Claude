extends Node

signal peer_connected(id: int)
signal peer_disconnected(id: int)
signal message_received(id: int, msg: Dictionary)

const PORT := 9001

var _tcp_server := TCPServer.new()
var _peers: Dictionary = {}
var _next_id := 1

func _ready() -> void:
	if _tcp_server.listen(PORT) != OK:
		push_error("Server: failed to listen on port %d" % PORT)
		set_process(false)
		return
	print("Server: listening on ws://localhost:%d" % PORT)

func _process(_delta: float) -> void:
	while _tcp_server.is_connection_available():
		var id := _next_id
		_next_id += 1
		var ws := WebSocketPeer.new()
		var err := ws.accept_stream(_tcp_server.take_connection())
		if err != OK:
			push_error("Server: accept_stream failed: %d" % err)
			continue
		_peers[id] = {"ws": ws, "welcomed": false}

	var to_remove: Array = []
	for id in _peers.keys():
		var entry: Dictionary = _peers[id]
		var peer: WebSocketPeer = entry["ws"]
		peer.poll()
		var state := peer.get_ready_state()

		if state == WebSocketPeer.STATE_OPEN:
			if not entry["welcomed"]:
				entry["welcomed"] = true
				print("Server: peer %d connected" % id)
				peer_connected.emit(id)
			while peer.get_available_packet_count() > 0:
				_receive(id, peer)
		elif state == WebSocketPeer.STATE_CLOSED:
			print("Server: peer %d disconnected (code %d)" % [id, peer.get_close_code()])
			peer_disconnected.emit(id)
			to_remove.append(id)
		# STATE_CONNECTING and STATE_CLOSING are transient; poll() advances them

	for id in to_remove:
		_peers.erase(id)

func _receive(id: int, peer: WebSocketPeer) -> void:
	var raw := peer.get_packet()
	var text := raw.get_string_from_utf8()
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		print("Server: peer %d sent invalid JSON: '%s'" % [id, text])
		peer.send_text(JSON.stringify({"type": "error", "message": "invalid JSON"}))
		return
	var msg: Dictionary = parsed
	# signal path: ship.gd and other subscribers handle domain commands (move, turn, get_position)
	message_received.emit(id, msg)
	# server path: handles server-level commands only (currently: ping)
	_handle_message(id, peer, msg)

func _handle_message(id: int, peer: WebSocketPeer, msg: Dictionary) -> void:
	var msg_type: String = msg.get("type", "")
	if msg_type != "command":
		peer.send_text(JSON.stringify({"type": "error", "message": "unknown message type: %s" % msg_type}))
		return
	var action: String = msg.get("action", "")
	print("Server: peer %d command '%s'" % [id, action])
	match action:
		"ping":
			peer.send_text(JSON.stringify({"type": "ack", "action": "ping", "peer_id": id, "status": "ok"}))
		_:
			pass

func send_to_peer(id: int, msg: Dictionary) -> void:
	if not _peers.has(id):
		return
	var peer: WebSocketPeer = _peers[id]["ws"]
	if peer.get_ready_state() == WebSocketPeer.STATE_OPEN:
		peer.send_text(JSON.stringify(msg))

func broadcast(msg: Dictionary) -> void:
	var text := JSON.stringify(msg)
	for id in _peers.keys():
		var entry: Dictionary = _peers[id]
		var peer: WebSocketPeer = entry["ws"]
		if peer.get_ready_state() == WebSocketPeer.STATE_OPEN:
			peer.send_text(text)
