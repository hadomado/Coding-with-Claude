extends Node

# Signals for Sub-plan 3 integration
signal missile_detonated(missile_id: int, pos_km: Vector2, hit_target_id: String)
signal enemy_alert_changed(new_state: String)
signal player_hit(attacker_pos: Vector2, base_damage: int)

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
	"missiles_fired": 0,
	"missile_launch_cooldown": 0.0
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
var _game_over_sent: bool = false
var _direct_fire_target: String = ""
var _pd_target_id: int = -1
var _enemy_pause_timer: float = 0.0
var _comms_silence_timer: float = 0.0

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
	_tick_direct_fire(delta)
	_tick_point_defence(delta)

func _tick_player(delta: float) -> void:
	if GameState.speed_kms <= 0.0:
		return
	var rad := deg_to_rad(GameState.heading_deg)
	GameState.position_km += Vector2(sin(rad), cos(rad)) * GameState.speed_kms * delta

func _tick_enemy(delta: float) -> void:
	if enemy["hull_hp"] <= 0:
		return
	var rad := deg_to_rad(enemy["heading_deg"])
	enemy["position_km"] = (enemy["position_km"] as Vector2) + Vector2(sin(rad), cos(rad)) * float(enemy["speed_kms"]) * delta
	if _enemy_pause_timer > 0.0:
		_enemy_pause_timer = maxf(0.0, _enemy_pause_timer - delta)
	if _comms_silence_timer > 0.0:
		_comms_silence_timer -= delta
		if _comms_silence_timer <= 0.0 and enemy["alert"] == "passive":
			enemy["alert"] = "active"
			enemy_alert_changed.emit("active")
			print("ExteriorSim: enemy goes ACTIVE after comms silence")
	_tick_enemy_ai(delta)

func _tick_enemy_ai(delta: float) -> void:
	if _enemy_pause_timer > 0.0:
		return
	var stealth := get_stealth_current()
	var dist := _distance(GameState.position_km, enemy["position_km"])

	# Passive → Active when player enters detection range (stealth reduces enemy range)
	if enemy["alert"] == "passive":
		var passive_detect := 30.0 / stealth  # ≈20km at stealth 1.5
		if dist <= passive_detect:
			enemy["alert"] = "active"
			enemy_alert_changed.emit("active")
			print("ExteriorSim: enemy ACTIVE alert — player at %.1fkm (effective range=%.1fkm)" % [dist, passive_detect])

	if enemy["alert"] == "active":
		# Turn toward player (45°/s)
		var btop := _bearing(enemy["position_km"], GameState.position_km)
		var diff := fmod(btop - float(enemy["heading_deg"]) + 540.0, 360.0) - 180.0
		enemy["heading_deg"] = fmod(float(enemy["heading_deg"]) + clampf(diff, -45.0 * delta, 45.0 * delta) + 360.0, 360.0)

		# Direct fire (range 15km, 3s cooldown)
		enemy["direct_fire_cooldown"] = float(enemy["direct_fire_cooldown"]) - delta
		if float(enemy["direct_fire_cooldown"]) <= 0.0 and dist <= 15.0:
			enemy["direct_fire_cooldown"] = 3.0
			print("ExteriorSim: enemy DIRECT FIRE at dist=%.1fkm" % dist)
			player_hit.emit(enemy["position_km"] as Vector2, 80)

		# Missile launch (range 60km, 2 missiles total, 15s between launches)
		enemy["missile_launch_cooldown"] = maxf(0.0, float(enemy["missile_launch_cooldown"]) - delta)
		if dist <= 60.0 and int(enemy["missiles_fired"]) < int(enemy["missile_count"]) and float(enemy["missile_launch_cooldown"]) <= 0.0:
			enemy["missiles_fired"] = int(enemy["missiles_fired"]) + 1
			var btop2 := _bearing(enemy["position_km"], GameState.position_km)
			var mid := spawn_missile(enemy["position_km"], btop2, "enemy")
			enemy["missile_launch_cooldown"] = 15.0
			print("ExteriorSim: enemy launched missile %d at bearing=%.1f°" % [mid, btop2])

func _tick_missiles(delta: float) -> void:
	var to_remove: Array = []
	for m in missiles:
		if m["state"] == "detonated":
			to_remove.append(m)
			continue

		# Move
		var rad: float = deg_to_rad(float(m["heading_deg"]))
		var step: float = float(m["speed_kms"]) * delta
		m["position_km"] = (m["position_km"] as Vector2) + Vector2(sin(rad), cos(rad)) * step
		m["range_flown"] = float(m["range_flown"]) + step

		# Arming countdown
		if float(m["arming_timer"]) > 0.0:
			m["arming_timer"] = float(m["arming_timer"]) - delta

		# Seeker activation (armed, still flying)
		if float(m["arming_timer"]) <= 0.0 and m["state"] == "flying":
			_missile_seek(m)

		# Terminal homing toward last known position
		if m["state"] == "terminal":
			var to_lkp: Vector2 = (m["last_known_pos"] as Vector2) - (m["position_km"] as Vector2)
			if to_lkp.length_squared() > 0.0001:
				var desired: float = fmod(rad_to_deg(atan2(to_lkp.x, to_lkp.y)) + 360.0, 360.0)
				var diff: float = fmod(desired - float(m["heading_deg"]) + 540.0, 360.0) - 180.0
				m["heading_deg"] = float(m["heading_deg"]) + clampf(diff, -45.0 * delta, 45.0 * delta)
				m["heading_deg"] = fmod(float(m["heading_deg"]) + 360.0, 360.0)

		# Max range: 80km
		if float(m["range_flown"]) >= 80.0:
			m["state"] = "detonated"
			missile_detonated.emit(m["id"], m["position_km"] as Vector2, "")
			to_remove.append(m)
			continue

		# Proximity fuse: 0.5km (armed only, cannot hit own source ship)
		if float(m["arming_timer"]) <= 0.0:
			if m["source_id"] == "player" and _distance(m["position_km"] as Vector2, enemy["position_km"]) <= 0.5:
				m["state"] = "detonated"
				missile_detonated.emit(m["id"], m["position_km"] as Vector2, "enemy")
				apply_enemy_damage(200)
				print("ExteriorSim: missile %d hit enemy" % m["id"])
				to_remove.append(m)
				continue
			if m["source_id"] != "player" and _distance(m["position_km"] as Vector2, GameState.position_km) <= 0.5:
				m["state"] = "detonated"
				missile_detonated.emit(m["id"], m["position_km"] as Vector2, "player")
				player_hit.emit(m["position_km"] as Vector2, 200)
				print("ExteriorSim: missile %d hit player" % m["id"])
				to_remove.append(m)
				continue
			for d in decoys:
				if _distance(m["position_km"] as Vector2, d["position_km"] as Vector2) <= 0.5:
					m["state"] = "detonated"
					missile_detonated.emit(m["id"], m["position_km"] as Vector2, "decoy_%d" % d["id"])
					d["hp"] = 0
					print("ExteriorSim: missile %d intercepted by decoy %d" % [m["id"], d["id"]])
					to_remove.append(m)
					break
			if m["state"] == "detonated":
				continue

	for m in to_remove:
		missiles.erase(m)

func _missile_seek(m: Dictionary) -> void:
	# Decoys preferred (10× weight) — check first
	for d in decoys:
		var bearing_to_d: float = _bearing(m["position_km"] as Vector2, d["position_km"] as Vector2)
		var angle_diff: float = abs(fmod(bearing_to_d - float(m["heading_deg"]) + 540.0, 360.0) - 180.0)
		if angle_diff <= 30.0:
			m["state"] = "terminal"
			m["last_known_pos"] = d["position_km"]
			return
	# Primary target
	var primary_pos: Vector2
	if m["source_id"] == "player":
		primary_pos = enemy["position_km"]
	else:
		primary_pos = GameState.position_km
	var bearing_to_primary: float = _bearing(m["position_km"] as Vector2, primary_pos)
	var angle_diff_primary: float = abs(fmod(bearing_to_primary - float(m["heading_deg"]) + 540.0, 360.0) - 180.0)
	if angle_diff_primary <= 30.0:
		m["state"] = "terminal"
		m["last_known_pos"] = primary_pos

func _tick_decoys(delta: float) -> void:
	var to_remove: Array = []
	for d in decoys:
		var rad: float = deg_to_rad(float(d["heading_deg"]))
		d["position_km"] = (d["position_km"] as Vector2) + Vector2(sin(rad), cos(rad)) * float(d["speed_kms"]) * delta
		d["lifetime_remaining"] = float(d["lifetime_remaining"]) - delta
		if float(d["lifetime_remaining"]) <= 0.0 or int(d["hp"]) <= 0:
			to_remove.append(d)
	for d in to_remove:
		decoys.erase(d)

func _run_passive_scan() -> void:
	radar_contacts.clear()
	var operator := GameState.crewed_by("radar_room")
	var sens_skill: int = 0
	if operator != "":
		sens_skill = int(GameState.crew[operator]["skills"].get("sensors", 0))
	var passive_range: float = maxf(25.0, 30.0 + float(sens_skill - 5))
	var base_error: float = maxf(1.0, 5.0 - float(sens_skill) * 0.4)
	var dist := _distance(GameState.position_km, enemy["position_km"])
	if dist <= passive_range:
		var bearing_abs := _bearing(GameState.position_km, enemy["position_km"])
		# Error scales linearly with distance: full base_error at max range, near-zero when close.
		var error_km: float = maxf(0.2, base_error * (dist / passive_range))
		var angle := randf() * TAU
		var r := randf() * error_km
		var offset := Vector2(cos(angle), sin(angle)) * r
		radar_contacts.append({
			"id": "contact_01",
			"bearing_deg": _to_relative_bearing(bearing_abs),
			"position_estimate": {
				"x": enemy["position_km"].x + offset.x,
				"y": enemy["position_km"].y + offset.y
			},
			"error_radius_km": error_km,
			"last_updated_sec": Time.get_ticks_msec() / 1000.0
		})

func _tick_tactical(delta: float) -> void:
	if _tactical_target == "":
		return
	if GameState.crewed_by("tactical") == "":
		_tactical_target = ""
		_tactical_dossier = {}
		return
	var found := false
	for c in radar_contacts:
		if c["id"] == _tactical_target:
			found = true
			break
	if not found:
		_tactical_target = ""
		_tactical_dossier = {}
		return
	_tactical_timer -= delta
	if _tactical_timer <= 0.0 and _tactical_dossier.is_empty():
		var operator := GameState.crewed_by("tactical")
		var tact_skill: int = int(GameState.crew[operator]["skills"].get("tactical", 5))
		var skill_spread: float = maxf(0.0, float(10 - tact_skill) * 5.0)
		_tactical_dossier = {
			"contact_id": _tactical_target,
			"class": "corvette",
			"displacement_estimate": "%.0f–%.0f tonnes" % [420.0 - skill_spread, 580.0 + skill_spread],
			"weapons_signatures": ["direct_fire_charging", "missile_lock"],
			"heading_deg": enemy["heading_deg"],
			"speed_kms": enemy["speed_kms"]
		}
		_tactical_timer = 0.0
		print("ExteriorSim: tactical dossier ready for %s" % _tactical_target)

func _tick_stealth_timers(delta: float) -> void:
	for key in _stealth_timers:
		if _stealth_timers[key] > 0.0:
			_stealth_timers[key] = maxf(0.0, _stealth_timers[key] - delta)

func _tick_direct_fire(delta: float) -> void:
	if _direct_fire_target == "":
		return
	if GameState.crewed_by("direct_fire") == "" or GameState.stations["direct_fire"]["hp"] == 0:
		return
	if _direct_fire_target != "enemy_ship_01" or int(enemy["hull_hp"]) <= 0:
		return
	var st: Dictionary = GameState.stations["direct_fire"]
	st["cooldown_remaining"] = maxf(0.0, float(st["cooldown_remaining"]) - delta)
	if float(st["cooldown_remaining"]) > 0.0:
		return
	var dist := _distance(GameState.position_km, enemy["position_km"])
	if dist > 15.0:
		return
	var operator := GameState.crewed_by("direct_fire")
	var wpn_skill: int = int(GameState.crew[operator]["skills"].get("weapons", 5))
	var accuracy: float = clampf(0.85 - (dist / 15.0) * 0.40 + float(wpn_skill) * 0.01, 0.0, 1.0)
	st["cooldown_remaining"] = 3.0
	if randf() <= accuracy:
		apply_enemy_damage(80)
		print("ExteriorSim: direct_fire HIT enemy at %.1fkm (acc=%.2f)" % [dist, accuracy])
		Server.broadcast({"type": "event", "event": "direct_fire_hit", "target": "enemy_ship_01", "dist_km": dist})
	else:
		print("ExteriorSim: direct_fire MISS at %.1fkm (acc=%.2f)" % [dist, accuracy])

func _tick_point_defence(delta: float) -> void:
	if _pd_target_id < 0:
		return
	if GameState.crewed_by("point_defence") == "" or GameState.stations["point_defence"]["hp"] == 0:
		return
	var target_pos: Vector2 = Vector2.ZERO
	var target_found := false
	for m in missiles:
		if m["id"] == _pd_target_id and m["state"] != "detonated":
			target_pos = m["position_km"]
			target_found = true
			break
	if not target_found:
		for d in decoys:
			if d["id"] == _pd_target_id and int(d["hp"]) > 0:
				target_pos = d["position_km"]
				target_found = true
				break
	if not target_found:
		_pd_target_id = -1
		GameState.stations["point_defence"]["current_action"] = ""
		return
	var st: Dictionary = GameState.stations["point_defence"]
	st["cooldown_remaining"] = maxf(0.0, float(st["cooldown_remaining"]) - delta)
	if float(st["cooldown_remaining"]) > 0.0:
		return
	var dist := _distance(GameState.position_km, target_pos)
	if dist > 8.0:
		return
	var operator := GameState.crewed_by("point_defence")
	var wpn_skill: int = int(GameState.crew[operator]["skills"].get("weapons", 5))
	var accuracy: float = clampf(0.90 - (dist / 8.0) * 0.30 + float(wpn_skill) * 0.01, 0.0, 1.0)
	st["cooldown_remaining"] = 1.0
	if randf() <= accuracy:
		for m in missiles:
			if m["id"] == _pd_target_id:
				m["hp"] = int(m["hp"]) - 30
				if int(m["hp"]) <= 0:
					m["state"] = "detonated"
					missile_detonated.emit(m["id"], m["position_km"] as Vector2, "pd_kill")
					_pd_target_id = -1
					GameState.stations["point_defence"]["current_action"] = ""
					print("ExteriorSim: point_defence DESTROYED missile %d" % m["id"])
				else:
					print("ExteriorSim: point_defence HIT missile %d (hp=%d)" % [m["id"], m["hp"]])
				return
		for d in decoys:
			if d["id"] == _pd_target_id:
				d["hp"] = int(d["hp"]) - 30
				if int(d["hp"]) <= 0:
					_pd_target_id = -1
					GameState.stations["point_defence"]["current_action"] = ""
					print("ExteriorSim: point_defence DESTROYED decoy %d" % d["id"])
				else:
					print("ExteriorSim: point_defence HIT decoy %d (hp=%d)" % [d["id"], d["hp"]])
				return
	else:
		print("ExteriorSim: point_defence MISS at %.1fkm" % dist)

func get_stealth_current() -> float:
	# Multiplicative so no combination can drive stealth to 0× or negative.
	# Penalty ratios derived from original flat values vs. stealth_base 1.5.
	var factor: float = 1.0
	if _stealth_timers["active_scan"] > 0.0:
		factor *= 0.667   # −0.5 equivalent (33% reduction)
	if _stealth_timers["missile_launch"] > 0.0:
		factor *= 0.800   # −0.3 equivalent (20% reduction)
	if GameState.speed_kms > 0.20:
		factor *= 0.867   # −0.2 equivalent (13% reduction)
	elif GameState.speed_kms < 0.05 and _stealth_timers["active_scan"] == 0.0 and _stealth_timers["missile_launch"] == 0.0:
		factor *= 1.200   # +0.3 equivalent (20% bonus)
	return GameState.stealth_base * factor

func check_player_game_over() -> void:
	if GameState.hull_hp <= 0 and not _game_over_sent:
		_game_over_sent = true
		Server.broadcast({"type": "game_over", "result": "lose", "reason": "ship_destroyed"})
		print("ExteriorSim: GAME OVER — LOSE (player ship destroyed)")

func apply_enemy_damage(base_damage: int) -> void:
	var net := maxi(0, base_damage - int(enemy["armor"]))
	enemy["hull_hp"] = maxi(0, int(enemy["hull_hp"]) - net)
	print("ExteriorSim: enemy takes %d damage (net), hull_hp=%d" % [net, enemy["hull_hp"]])
	_check_enemy_game_over()

func _check_enemy_game_over() -> void:
	if int(enemy["hull_hp"]) <= 0 and not _game_over_sent:
		_game_over_sent = true
		Server.broadcast({"type": "game_over", "result": "win", "reason": "enemy_destroyed"})
		print("ExteriorSim: GAME OVER — WIN (enemy destroyed)")

func spawn_missile(origin_km: Vector2, bearing_deg: float, source_id: String) -> int:
	# Sub-plan 3: add `if source_id == "player": _stealth_timers["missile_launch"] = 30.0` here
	_missile_id_counter += 1
	var mid := _missile_id_counter
	missiles.append({
		"id": mid,
		"source_id": source_id,
		"position_km": origin_km,
		"heading_deg": bearing_deg,
		"speed_kms": 3.0,
		"hp": 50,
		"state": "flying",   # "flying" | "terminal" | "detonated"
		"arming_timer": 2.0,
		"last_known_pos": Vector2.ZERO,
		"range_flown": 0.0
	})
	print("ExteriorSim: missile %d spawned from '%s', bearing=%.1f°" % [mid, source_id, bearing_deg])
	return mid

func spawn_decoy(origin_km: Vector2, bearing_deg: float) -> int:
	_missile_id_counter += 1
	var did := _missile_id_counter
	decoys.append({
		"id": did,
		"position_km": origin_km,
		"heading_deg": bearing_deg,
		"speed_kms": 0.5,
		"hp": 20,
		"lifetime_remaining": 30.0
	})
	print("ExteriorSim: decoy %d spawned, bearing=%.1f°" % [did, bearing_deg])
	return did

func _bearing(from_km: Vector2, to_km: Vector2) -> float:
	var d := to_km - from_km
	return fmod(rad_to_deg(atan2(d.x, d.y)) + 360.0, 360.0)

func _to_relative_bearing(abs_bearing: float) -> float:
	return fmod(abs_bearing - GameState.heading_deg + 360.0, 360.0)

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
		"debug_spawn_missile":    _cmd_debug_spawn_missile(peer_id, data)
		"station_action":
			var sid: String = data.get("station_id", "")
			match sid:
				"radar_room": _action_radar_room(peer_id, data, data.get("action", ""))
				"tactical":   _action_tactical(peer_id, data, data.get("action", ""))
				"silo_a", "silo_b":
					_action_silo(peer_id, data, data.get("action", ""), sid)
				"direct_fire":
					_action_direct_fire(peer_id, data, data.get("action", ""))
				"point_defence":
					_action_point_defence(peer_id, data, data.get("action", ""))
				"comms":
					_action_comms(peer_id, data, data.get("action", ""))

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

func _cmd_debug_spawn_missile(peer_id: int, data: Dictionary) -> void:
	var bearing: float = float(data.get("bearing_deg", 0.0))
	var mid := spawn_missile(GameState.position_km, bearing, "player")
	Server.send_to_peer(peer_id, {
		"type": "ack", "action": "debug_spawn_missile", "peer_id": peer_id,
		"missile_id": mid, "status": "ok"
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

func _action_radar_room(peer_id: int, data: Dictionary, action: String) -> void:
	if action != "active_scan":
		Server.send_to_peer(peer_id, {"type": "error", "message": "unknown radar_room action: %s" % action})
		return
	var operator := GameState.crewed_by("radar_room")
	if operator == "":
		Server.send_to_peer(peer_id, {"type": "error", "message": "no crew at radar_room"})
		return
	if GameState.stations["radar_room"]["hp"] == 0:
		Server.send_to_peer(peer_id, {"type": "error", "message": "radar_room is offline"})
		return
	if float(GameState.stations["radar_room"].get("cooldown_remaining", 0.0)) > 0.0:
		Server.send_to_peer(peer_id, {"type": "error", "message": "radar_room on cooldown (%.1fs)" % float(GameState.stations["radar_room"]["cooldown_remaining"])})
		return
	var bearing_deg_rel: float = float(data.get("bearing_deg", 0.0))
	# bearing_deg is relative to ship heading — convert to world bearing for cone math
	var bearing_deg_world: float = fmod(bearing_deg_rel + GameState.heading_deg + 360.0, 360.0)
	var cone_deg: float = float(data.get("cone_deg", 30.0))
	var sens_skill: int = int(GameState.crew[operator]["skills"].get("sensors", 0))
	var base_active_error: float = maxf(0.3, (5.0 - float(sens_skill) * 0.4) * 0.30)
	var results: Array = []
	var dist := _distance(GameState.position_km, enemy["position_km"])
	if dist <= 50.0:
		var bearing_to_enemy := _bearing(GameState.position_km, enemy["position_km"])
		var diff: float = abs(fmod(bearing_to_enemy - bearing_deg_world + 540.0, 360.0) - 180.0)
		if diff <= cone_deg / 2.0:
			# Error scales linearly with distance: full base error at 50km active range.
			var error_km: float = maxf(0.15, base_active_error * (dist / 50.0))
			var angle := randf() * TAU
			var r := randf() * error_km
			var offset := Vector2(cos(angle), sin(angle)) * r
			results.append({
				"id": "contact_01",
				"bearing_deg": _to_relative_bearing(bearing_to_enemy),
				"position_estimate": {
					"x": enemy["position_km"].x + offset.x,
					"y": enemy["position_km"].y + offset.y
				},
				"error_radius_km": error_km,
				"displacement_estimate_tonnes": {"min": 400, "max": 600},
				"last_updated_sec": Time.get_ticks_msec() / 1000.0
			})
	# Active scan returns higher-precision contacts in the response but does not
	# persist them into radar_contacts — passive scan owns that array and overwrites
	# it each second. Sub-plan 3 consumers should use the ack payload for active data.
	GameState.stations["radar_room"]["cooldown_remaining"] = 10.0
	GameState.stations["radar_room"]["current_action"] = "active_scan"
	_stealth_timers["active_scan"] = 30.0
	Server.send_to_peer(peer_id, {
		"type": "ack", "action": "station_action", "peer_id": peer_id,
		"station_id": "radar_room", "action_taken": "active_scan",
		"contacts": results, "status": "ok",
		"stealth_penalty": "-0.5 for 30s"
	})

func _action_silo(peer_id: int, data: Dictionary, action: String, sid: String) -> void:
	if action != "fire":
		Server.send_to_peer(peer_id, {"type": "error", "message": "unknown silo action: %s" % action})
		return
	var operator := GameState.crewed_by(sid)
	if operator == "":
		Server.send_to_peer(peer_id, {"type": "error", "message": "no crew at %s" % sid})
		return
	if GameState.stations[sid]["hp"] == 0:
		Server.send_to_peer(peer_id, {"type": "error", "message": "%s is offline" % sid})
		return
	if float(GameState.stations[sid]["cooldown_remaining"]) > 0.0:
		Server.send_to_peer(peer_id, {"type": "error", "message": "%s on cooldown (%.1fs)" % [sid, float(GameState.stations[sid]["cooldown_remaining"])]})
		return
	var payload: String = GameState.magazine.get(sid, "")
	if payload == "":
		Server.send_to_peer(peer_id, {"type": "error", "message": "%s is empty — load a payload first" % sid})
		return
	var bearing_rel: float = float(data.get("bearing_deg", 0.0))
	var bearing_world: float = fmod(bearing_rel + GameState.heading_deg + 360.0, 360.0)
	var spawn_id: int
	if payload == "asm":
		spawn_id = spawn_missile(GameState.position_km, bearing_world, "player")
		_stealth_timers["missile_launch"] = 30.0
	else:  # decoy
		spawn_id = spawn_decoy(GameState.position_km, bearing_world)
	GameState.magazine[sid] = ""
	GameState.stations[sid]["cooldown_remaining"] = 5.0
	GameState.stations[sid]["current_action"] = "fired_%s" % payload
	Server.send_to_peer(peer_id, {
		"type": "ack", "action": "station_action", "peer_id": peer_id,
		"station_id": sid, "action_taken": "fire",
		"payload": payload, "spawn_id": spawn_id,
		"bearing_deg": bearing_rel, "status": "ok"
	})

func _action_direct_fire(peer_id: int, data: Dictionary, action: String) -> void:
	if action != "designate_target":
		Server.send_to_peer(peer_id, {"type": "error", "message": "unknown direct_fire action: %s" % action})
		return
	var operator := GameState.crewed_by("direct_fire")
	if operator == "":
		Server.send_to_peer(peer_id, {"type": "error", "message": "no crew at direct_fire"})
		return
	if GameState.stations["direct_fire"]["hp"] == 0:
		Server.send_to_peer(peer_id, {"type": "error", "message": "direct_fire is offline"})
		return
	var target_id: String = data.get("target_id", "")
	_direct_fire_target = target_id
	GameState.stations["direct_fire"]["current_action"] = "targeting:%s" % target_id
	Server.send_to_peer(peer_id, {
		"type": "ack", "action": "station_action", "peer_id": peer_id,
		"station_id": "direct_fire", "action_taken": "designate_target",
		"target_id": target_id, "status": "ok"
	})

func _action_point_defence(peer_id: int, data: Dictionary, action: String) -> void:
	if action != "designate_target":
		Server.send_to_peer(peer_id, {"type": "error", "message": "unknown point_defence action: %s" % action})
		return
	var operator := GameState.crewed_by("point_defence")
	if operator == "":
		Server.send_to_peer(peer_id, {"type": "error", "message": "no crew at point_defence"})
		return
	if GameState.stations["point_defence"]["hp"] == 0:
		Server.send_to_peer(peer_id, {"type": "error", "message": "point_defence is offline"})
		return
	var target_id_raw: Variant = data.get("target_id", -1)
	var target_id: int = int(target_id_raw) if typeof(target_id_raw) == TYPE_INT or typeof(target_id_raw) == TYPE_FLOAT else -1
	_pd_target_id = target_id
	GameState.stations["point_defence"]["current_action"] = "targeting:%d" % target_id
	Server.send_to_peer(peer_id, {
		"type": "ack", "action": "station_action", "peer_id": peer_id,
		"station_id": "point_defence", "action_taken": "designate_target",
		"target_id": target_id, "status": "ok"
	})

func _action_comms(peer_id: int, data: Dictionary, action: String) -> void:
	if action != "transmit":
		Server.send_to_peer(peer_id, {"type": "error", "message": "unknown comms action: %s" % action})
		return
	var operator := GameState.crewed_by("comms")
	if operator == "":
		Server.send_to_peer(peer_id, {"type": "error", "message": "no crew at comms"})
		return
	if GameState.stations["comms"]["hp"] == 0:
		Server.send_to_peer(peer_id, {"type": "error", "message": "comms is offline"})
		return
	var mode: String = data.get("mode", "")
	if mode not in ["true_id", "false_id", "silence"]:
		Server.send_to_peer(peer_id, {"type": "error", "message": "invalid mode: %s (valid: true_id, false_id, silence)" % mode})
		return
	var cmd_skill: int = int(GameState.crew[operator]["skills"].get("command", 5))
	var roll: int = randi_range(1, 10) + cmd_skill
	var outcome: String
	match mode:
		"true_id":
			if roll >= 8:
				outcome = "success_standing_down"
				enemy["alert"] = "passive"
				enemy["hull_hp"] = 0
				if not _game_over_sent:
					_game_over_sent = true
					Server.broadcast({"type": "game_over", "result": "win", "reason": "diplomatic_resolution"})
					print("ExteriorSim: GAME OVER — WIN (diplomatic resolution, roll=%d)" % roll)
			else:
				outcome = "failure_no_effect"
		"false_id":
			if roll >= 12:
				outcome = "success_paused_20s"
				_enemy_pause_timer = 20.0
			else:
				outcome = "failure_enemy_alert"
				if enemy["alert"] == "passive":
					enemy["alert"] = "active"
					enemy_alert_changed.emit("active")
		"silence":
			outcome = "silence_timer_started"
			_comms_silence_timer = 5.0
	Server.send_to_peer(peer_id, {
		"type": "ack", "action": "station_action", "peer_id": peer_id,
		"station_id": "comms", "action_taken": "transmit",
		"mode": mode, "roll": roll, "cmd_skill": cmd_skill, "outcome": outcome, "status": "ok"
	})

func _action_tactical(peer_id: int, data: Dictionary, action: String) -> void:
	if action != "track_contact":
		Server.send_to_peer(peer_id, {"type": "error", "message": "unknown tactical action: %s" % action})
		return
	var operator := GameState.crewed_by("tactical")
	if operator == "":
		Server.send_to_peer(peer_id, {"type": "error", "message": "no crew at tactical"})
		return
	if GameState.stations["tactical"]["hp"] == 0:
		Server.send_to_peer(peer_id, {"type": "error", "message": "tactical is offline"})
		return
	var contact_id: String = data.get("contact_id", "")
	var contact_exists := false
	for c in radar_contacts:
		if c["id"] == contact_id:
			contact_exists = true
			break
	if not contact_exists:
		Server.send_to_peer(peer_id, {"type": "error", "message": "contact '%s' not in radar returns" % contact_id})
		return
	if _tactical_target == contact_id and not _tactical_dossier.is_empty():
		Server.send_to_peer(peer_id, {
			"type": "ack", "action": "station_action", "peer_id": peer_id,
			"station_id": "tactical", "action_taken": "track_contact",
			"status": "dossier_ready", "dossier": _tactical_dossier
		})
		return
	if _tactical_target != contact_id:
		_tactical_target = contact_id
		_tactical_timer = 5.0
		_tactical_dossier = {}
	var tact_skill: int = int(GameState.crew[operator]["skills"].get("tactical", 5))
	Server.send_to_peer(peer_id, {
		"type": "ack", "action": "station_action", "peer_id": peer_id,
		"station_id": "tactical", "action_taken": "track_contact",
		"status": "tracking", "contact_id": contact_id,
		"eta_seconds": _tactical_timer, "operator_tactical_skill": tact_skill
	})
