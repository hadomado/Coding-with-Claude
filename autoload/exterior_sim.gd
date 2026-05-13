extends Node

# Signals for Sub-plan 3 integration
signal missile_detonated(missile_id: int, pos_km: Vector2, hit_target_id: String)
signal enemy_alert_changed(new_state: String)

# Coordinate system: Vector2(x=east_km, y=north_km)
# Bearing: 0=North(+Y), clockwise. bearing = fmod(deg(atan2(dx,dy))+360,360)
# Enemy starts at (20,90)km → bearing ≈12.5°≈013° from (0,0), dist≈92km

var enemy: Dictionary = {
	"id": "enemy_ship_01",
	"position_km": Vector2(20.0, 90.0),
	"heading_deg": 200.0,
	"speed_kms": 0.10,
	"hull_hp": 500, "hull_hp_max": 500,
	"armor": 15,
	"alert": "passive",
	"direct_fire_cooldown": 0.0,
	"missile_count": 2,
	"missiles_fired": 0
}

var missiles: Array = []
var decoys: Array = []
var radar_contacts: Array = []

var _radar_timer: float = 1.0
var _tactical_target: String = ""
var _tactical_timer: float = 0.0
var _tactical_dossier: Dictionary = {}
var _missile_id_counter: int = 0
var _stealth_timers: Dictionary = {"active_scan": 0.0, "missile_launch": 0.0}

func _ready() -> void:
	Server.message_received.connect(_on_message)
	print("ExteriorSim: initialized, enemy at (%.1f,%.1f)km bearing=%.1f°" % [
		enemy["position_km"].x, enemy["position_km"].y,
		_bearing(GameState.position_km, enemy["position_km"])
	])

func _process(delta: float) -> void:
	_tick_player(delta)
	_tick_enemy(delta)
	_tick_missiles(delta)
	_tick_decoys(delta)
	_radar_timer -= delta
	if _radar_timer <= 0.0:
		_radar_timer = 1.0
		_run_passive_scan()
	_tick_tactical(delta)
	_tick_stealth_timers(delta)

func _tick_player(delta: float) -> void:
	if GameState.speed_kms <= 0.0:
		return
	var rad := deg_to_rad(GameState.heading_deg)
	GameState.position_km += Vector2(sin(rad), cos(rad)) * GameState.speed_kms * delta

func _tick_enemy(_delta: float) -> void:
	pass  # Task 4

func _tick_missiles(_delta: float) -> void:
	pass  # Task 3

func _tick_decoys(_delta: float) -> void:
	pass  # Task 3

func _run_passive_scan() -> void:
	radar_contacts.clear()
	var operator := GameState.crewed_by("radar_room")
	var sens_skill: int = 0
	if operator != "":
		sens_skill = int(GameState.crew[operator]["skills"].get("sensors", 0))
	var passive_range: float = maxf(25.0, 30.0 + float(sens_skill - 5))
	var error_km: float = maxf(1.0, 5.0 - float(sens_skill) * 0.4)
	var dist := _distance(GameState.position_km, enemy["position_km"])
	if dist <= passive_range:
		var bearing := _bearing(GameState.position_km, enemy["position_km"])
		var angle := randf() * TAU
		var r := randf() * error_km
		var offset := Vector2(cos(angle), sin(angle)) * r
		radar_contacts.append({
			"id": "contact_01",
			"bearing_deg": bearing,
			"position_estimate": {
				"x": enemy["position_km"].x + offset.x,
				"y": enemy["position_km"].y + offset.y
			},
			"error_radius_km": error_km,
			"last_updated_sec": Time.get_ticks_msec() / 1000.0
		})

func _tick_tactical(_delta: float) -> void:
	pass  # Task 5

func _tick_stealth_timers(delta: float) -> void:
	for key in _stealth_timers:
		if _stealth_timers[key] > 0.0:
			_stealth_timers[key] = maxf(0.0, _stealth_timers[key] - delta)

func get_stealth_current() -> float:
	var mod: float = 0.0
	if _stealth_timers["active_scan"] > 0.0:
		mod -= 0.5
	if _stealth_timers["missile_launch"] > 0.0:
		mod -= 0.3
	if GameState.speed_kms > 0.20:
		mod -= 0.2
	elif GameState.speed_kms < 0.05 and _stealth_timers["active_scan"] == 0.0 and _stealth_timers["missile_launch"] == 0.0:
		mod += 0.3
	return GameState.stealth_base + mod

func spawn_missile(_origin_km: Vector2, _bearing_deg: float, _source_id: String) -> int:
	return -1  # Task 3

func spawn_decoy(_origin_km: Vector2, _bearing_deg: float) -> int:
	return -1  # Task 3

func _bearing(from_km: Vector2, to_km: Vector2) -> float:
	var d := to_km - from_km
	return fmod(rad_to_deg(atan2(d.x, d.y)) + 360.0, 360.0)

func _distance(a: Vector2, b: Vector2) -> float:
	return a.distance_to(b)

func _on_message(peer_id: int, msg: Dictionary) -> void:
	if msg.get("type", "") != "command":
		return
	var action: String = msg.get("action", "")
	var data: Dictionary = msg.get("data", {})
	match action:
		"set_heading":            _cmd_set_heading(peer_id, data)
		"set_speed":              _cmd_set_speed(peer_id, data)
		"get_exterior_state":     _cmd_get_exterior_state(peer_id)
		"get_radar_returns":      _cmd_get_radar_returns(peer_id)
		"debug_teleport_enemy":   _cmd_debug_teleport_enemy(peer_id, data)
		"debug_spawn_missile":    pass  # Task 3
		"station_action":
			var sid: String = data.get("station_id", "")
			match sid:
				"radar_room": pass  # Task 5
				"tactical":   pass  # Task 5

func _cmd_set_heading(peer_id: int, data: Dictionary) -> void:
	var h: float = float(data.get("heading_deg", GameState.heading_deg))
	GameState.heading_deg = fmod(h + 360.0, 360.0)
	Server.send_to_peer(peer_id, {
		"type": "ack", "action": "set_heading", "peer_id": peer_id,
		"heading_deg": GameState.heading_deg, "status": "ok"
	})

func _cmd_set_speed(peer_id: int, data: Dictionary) -> void:
	var s: float = float(data.get("speed_kms", GameState.speed_kms))
	GameState.speed_kms = clampf(s, 0.0, 0.25)
	Server.send_to_peer(peer_id, {
		"type": "ack", "action": "set_speed", "peer_id": peer_id,
		"speed_kms": GameState.speed_kms, "status": "ok"
	})

func _cmd_get_exterior_state(peer_id: int) -> void:
	var missile_list: Array = []
	for m in missiles:
		missile_list.append({
			"id": m["id"],
			"position": {"x": m["position_km"].x, "y": m["position_km"].y},
			"heading_deg": m["heading_deg"], "state": m["state"], "hp": m["hp"]
		})
	var decoy_list: Array = []
	for d in decoys:
		decoy_list.append({
			"id": d["id"],
			"position": {"x": d["position_km"].x, "y": d["position_km"].y},
			"time_remaining": d["lifetime_remaining"], "hp": d["hp"]
		})
	Server.send_to_peer(peer_id, {
		"type": "ack", "action": "get_exterior_state", "peer_id": peer_id,
		"missiles": missile_list,
		"decoys": decoy_list
	})

func _cmd_debug_teleport_enemy(peer_id: int, data: Dictionary) -> void:
	enemy["position_km"] = Vector2(
		float(data.get("x", enemy["position_km"].x)),
		float(data.get("y", enemy["position_km"].y))
	)
	Server.send_to_peer(peer_id, {
		"type": "ack", "action": "debug_teleport_enemy", "peer_id": peer_id,
		"position": {"x": enemy["position_km"].x, "y": enemy["position_km"].y},
		"bearing_from_player": _bearing(GameState.position_km, enemy["position_km"]),
		"dist_km": _distance(GameState.position_km, enemy["position_km"]),
		"status": "ok"
	})

func _cmd_get_radar_returns(peer_id: int) -> void:
	Server.send_to_peer(peer_id, {
		"type": "ack", "action": "get_radar_returns", "peer_id": peer_id,
		"contacts": radar_contacts
	})
