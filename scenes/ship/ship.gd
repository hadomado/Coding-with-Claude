extends CharacterBody2D

@export var thrust: float = 300.0
@export var turn_rate: float = 3.0
@export var drag: float = 0.98

@onready var _light: Polygon2D = $StatusLight

var throttle: float = 0.0
var turn_dir: float = 0.0
var _connected_peers: Dictionary = {}

func _ready() -> void:
	position = get_viewport_rect().size / 2
	Server.peer_connected.connect(_on_peer_connected)
	Server.peer_disconnected.connect(_on_peer_disconnected)
	Server.message_received.connect(_on_message_received)
	_update_light()

func _physics_process(delta: float) -> void:
	rotation += turn_dir * turn_rate * delta
	velocity += transform.x * throttle * thrust * delta
	velocity *= drag
	move_and_slide()

func _on_peer_connected(id: int) -> void:
	_connected_peers[id] = true
	_update_light()

func _on_peer_disconnected(id: int) -> void:
	_connected_peers.erase(id)
	throttle = 0.0
	turn_dir = 0.0
	_update_light()

func _update_light() -> void:
	if not _connected_peers.is_empty():
		_light.color = Color(0.1, 1.0, 0.2)
	else:
		_light.color = Color(1.0, 0.1, 0.1)

func _on_message_received(id: int, msg: Dictionary) -> void:
	if msg.get("type", "") != "command":
		return
	var action: String = msg.get("action", "")
	var data: Dictionary = msg.get("data", {})
	match action:
		"move":
			throttle = clampf(float(data.get("throttle", 0.0)), -1.0, 1.0)
			Server.send_to_peer(id, {"type": "ack", "action": "move", "peer_id": id, "status": "ok"})
		"turn":
			turn_dir = clampf(float(data.get("direction", 0.0)), -1.0, 1.0)
			Server.send_to_peer(id, {"type": "ack", "action": "turn", "peer_id": id, "status": "ok"})
		"get_position":
			Server.send_to_peer(id, {
				"type": "ack", "action": "get_position", "peer_id": id,
				"position": {"x": position.x, "y": position.y},
				"rotation": rotation,
				"velocity": {"x": velocity.x, "y": velocity.y}
			})
