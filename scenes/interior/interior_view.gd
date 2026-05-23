extends Node2D

const CELL_SIZE: int = 40
const GRID_OFFSET: Vector2 = Vector2(20.0, 20.0)

const STATION_RECTS: Dictionary = {
	"bridge":            Rect2i(1, 1, 4, 2),
	"comms":             Rect2i(6, 1, 3, 2),
	"tactical":          Rect2i(1, 4, 3, 2),
	"radar_room":        Rect2i(6, 4, 3, 2),
	"hangar":            Rect2i(1, 7, 9, 3),
	"shields_port":      Rect2i(1, 11, 2, 2),
	"shields_starboard": Rect2i(8, 11, 2, 2),
	"point_defence":     Rect2i(1, 14, 2, 2),
	"silo_a":            Rect2i(3, 14, 2, 2),
	"silo_b":            Rect2i(6, 14, 2, 2),
	"direct_fire":       Rect2i(8, 14, 2, 2),
	"reactor":           Rect2i(2, 16, 2, 1),
	"battery":           Rect2i(6, 16, 2, 1),
	"ew_suite":          Rect2i(10, 16, 1, 1),
}

const STATION_COLORS: Dictionary = {
	"bridge":            Color(0.2, 0.4, 0.8, 0.7),
	"comms":             Color(0.2, 0.7, 0.7, 0.7),
	"tactical":          Color(0.7, 0.4, 0.1, 0.7),
	"radar_room":        Color(0.1, 0.6, 0.4, 0.7),
	"hangar":            Color(0.5, 0.3, 0.6, 0.7),
	"shields_port":      Color(0.2, 0.5, 0.9, 0.7),
	"shields_starboard": Color(0.2, 0.5, 0.9, 0.7),
	"point_defence":     Color(0.9, 0.3, 0.2, 0.7),
	"silo_a":            Color(0.9, 0.6, 0.1, 0.7),
	"silo_b":            Color(0.9, 0.6, 0.1, 0.7),
	"direct_fire":       Color(0.9, 0.2, 0.2, 0.7),
	"reactor":           Color(0.3, 0.9, 0.3, 0.7),
	"battery":           Color(0.6, 0.9, 0.3, 0.7),
	"ew_suite":          Color(0.5, 0.5, 0.5, 0.7),
}

const STATION_LABELS: Dictionary = {
	"bridge": "BRG", "comms": "COM", "tactical": "TAC",
	"radar_room": "RAD", "hangar": "HNG",
	"shields_port": "SH-P", "shields_starboard": "SH-S",
	"point_defence": "PD", "silo_a": "SLA", "silo_b": "SLB",
	"direct_fire": "DF", "reactor": "RCT", "battery": "BAT", "ew_suite": "EW",
}

const CREW_SCENE = preload("res://scenes/interior/crew_member.tscn")

var _crew_nodes: Dictionary = {}  # crew_id -> CrewMember node

func _ready() -> void:
	print("InteriorView: ready")
	_spawn_crew()
	Server.message_received.connect(_on_message)
	ExteriorSim.player_hit.connect(_on_player_hit)

func _process(delta: float) -> void:
	for sid in GameState.stations:
		var st: Dictionary = GameState.stations[sid]
		if st["cooldown_remaining"] > 0.0:
			st["cooldown_remaining"] = maxf(0.0, st["cooldown_remaining"] - delta)
			if st["cooldown_remaining"] == 0.0:
				st["current_action"] = ""

	# Shield recharge: active when either shields station is crewed
	var shields_operator := GameState.crewed_by("shields_port")
	if shields_operator == "":
		shields_operator = GameState.crewed_by("shields_starboard")
	if shields_operator != "":
		var eng_skill: int = int(GameState.crew[shields_operator]["skills"].get("engineering", 0))
		var rate: float = 10.0 + float(eng_skill) * 0.5
		for arc in ["fore", "aft", "port", "starboard"]:
			GameState.shields[arc] = mini(200, GameState.shields[arc] + int(rate * delta))

	queue_redraw()

func cell_to_pixel(cell: Vector2i) -> Vector2:
	return GRID_OFFSET + Vector2(cell.x * CELL_SIZE, cell.y * CELL_SIZE)

func cell_center(cell: Vector2i) -> Vector2:
	return cell_to_pixel(cell) + Vector2(CELL_SIZE * 0.5, CELL_SIZE * 0.5)

func _draw() -> void:
	# Draw all cells (hull dark, floor slightly lighter)
	for col in range(0, 12):
		for row in range(0, 18):
			var rect := Rect2(cell_to_pixel(Vector2i(col, row)), Vector2(CELL_SIZE, CELL_SIZE))
			if col == 0 or col == 11 or row == 0 or row == 17:
				draw_rect(rect, Color(0.08, 0.08, 0.1))
			else:
				draw_rect(rect, Color(0.15, 0.15, 0.2))
				draw_rect(rect, Color(0.25, 0.25, 0.3), false, 0.5)

	# Draw station overlays with HP bar
	for sid in STATION_RECTS:
		var sr: Rect2i = STATION_RECTS[sid]
		var pixel_rect := Rect2(
			GRID_OFFSET + Vector2(sr.position.x * CELL_SIZE, sr.position.y * CELL_SIZE),
			Vector2(sr.size.x * CELL_SIZE, sr.size.y * CELL_SIZE)
		)
		var col: Color = STATION_COLORS.get(sid, Color(0.4, 0.4, 0.4, 0.7))
		if sid == "tactical" and ExteriorSim._tactical_target != "":
			col = Color(0.9, 0.7, 0.1, 0.9)   # gold = actively tracking
		draw_rect(pixel_rect, col)
		draw_rect(pixel_rect, col.lightened(0.3), false, 1.5)

		var label: String = STATION_LABELS.get(sid, sid)
		var font := ThemeDB.fallback_font
		var font_size: int = 9
		var text_size: Vector2 = font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
		var label_pos: Vector2 = pixel_rect.get_center() + Vector2(-text_size.x * 0.5, font_size * 0.35)
		draw_string(font, label_pos, label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color.WHITE)

		if GameState.stations.has(sid):
			var st: Dictionary = GameState.stations[sid]
			var hp_pct: float = float(st["hp"]) / float(st["hp_max"])
			var bar_y: float = pixel_rect.position.y + pixel_rect.size.y - 4.0
			draw_rect(Rect2(pixel_rect.position.x + 1, bar_y, pixel_rect.size.x - 2, 3), Color(0.3, 0.1, 0.1))
			draw_rect(Rect2(pixel_rect.position.x + 1, bar_y, (pixel_rect.size.x - 2) * hp_pct, 3), Color(0.1, 0.8, 0.2))

	# Draw crew cell markers (yellow dot = crew must stand here to operate)
	for sid in GameState.stations:
		var cc: Vector2i = GameState.stations[sid]["crew_cell"]
		draw_circle(cell_center(cc), 3.0, Color(1.0, 1.0, 0.0, 0.5))

func _spawn_crew() -> void:
	for cid in GameState.crew:
		var c: Dictionary = GameState.crew[cid]
		if c["hp"] <= 0:
			continue
		var node: Node2D = CREW_SCENE.instantiate()
		add_child(node)
		node.init(cid, c["cell"])
		node.cell_changed.connect(_on_crew_cell_changed)
		node.arrived.connect(_on_crew_arrived)
		_crew_nodes[cid] = node

func _on_crew_cell_changed(cid: String, cell: Vector2i) -> void:
	if GameState.crew.has(cid):
		GameState.crew[cid]["cell"] = cell

func _on_crew_arrived(cid: String, cell: Vector2i) -> void:
	GameState.crew[cid]["cell"] = cell
	print("InteriorView: %s arrived at (%d,%d)" % [cid, cell.x, cell.y])
	for sid in GameState.stations:
		var st: Dictionary = GameState.stations[sid]
		if st["crew_cell"] == cell and GameState.crew[cid]["station"] == sid:
			print("InteriorView: %s now operating %s" % [cid, sid])

func _on_message(peer_id: int, msg: Dictionary) -> void:
	if msg.get("type", "") != "command":
		return
	var action: String = msg.get("action", "")
	var data: Dictionary = msg.get("data", {})
	match action:
		"assign_crew":    _cmd_assign_crew(peer_id, data)
		"move_crew":      _cmd_move_crew(peer_id, data)
		"station_action": _cmd_station_action(peer_id, data)
		"get_crew_status":    _cmd_get_crew_status(peer_id)
		"get_station_status": _cmd_get_station_status(peer_id)
		"get_ship_state":     _cmd_get_ship_state(peer_id)

func _cmd_assign_crew(peer_id: int, data: Dictionary) -> void:
	var cid: String = data.get("crew_id", "")
	var sid: String = data.get("station_id", "")
	if not GameState.crew.has(cid):
		Server.send_to_peer(peer_id, {"type": "error", "message": "unknown crew_id: %s" % cid})
		return
	if not GameState.stations.has(sid):
		Server.send_to_peer(peer_id, {"type": "error", "message": "unknown station_id: %s" % sid})
		return
	var c: Dictionary = GameState.crew[cid]
	if c["hp"] <= 0:
		Server.send_to_peer(peer_id, {"type": "error", "message": "%s is incapacitated" % cid})
		return
	var dest: Vector2i = GameState.stations[sid]["crew_cell"]
	if c["cell"] == dest:
		GameState.crew[cid]["station"] = sid
		Server.send_to_peer(peer_id, {"type": "ack", "action": "assign_crew", "peer_id": peer_id, "status": "arrived", "crew_id": cid, "station_id": sid})
		return
	var path: Array[Vector2i] = GameState.grid.find_path(c["cell"], dest)
	if path.is_empty():
		Server.send_to_peer(peer_id, {"type": "error", "message": "no path to %s" % sid})
		return
	if not _crew_nodes.has(cid):
		Server.send_to_peer(peer_id, {"type": "error", "message": "no node for crew member %s" % cid})
		return
	GameState.crew[cid]["station"] = sid          # only set after path verified
	_crew_nodes[cid].set_destination(path)
	var eta: float = float(path.size()) / 2.0
	Server.send_to_peer(peer_id, {"type": "ack", "action": "assign_crew", "peer_id": peer_id, "status": "walking", "crew_id": cid, "station_id": sid, "eta_seconds": eta})

func _cmd_move_crew(peer_id: int, data: Dictionary) -> void:
	var cid: String = data.get("crew_id", "")
	var cell_data: Dictionary = data.get("cell", {})
	if not GameState.crew.has(cid):
		Server.send_to_peer(peer_id, {"type": "error", "message": "unknown crew_id: %s" % cid})
		return
	var dest := Vector2i(int(cell_data.get("col", -1)), int(cell_data.get("row", -1)))
	if not GameState.grid.is_floor(dest):
		Server.send_to_peer(peer_id, {"type": "error", "message": "cell (%d,%d) is not walkable" % [dest.x, dest.y]})
		return
	var c: Dictionary = GameState.crew[cid]
	if c["hp"] <= 0:
		Server.send_to_peer(peer_id, {"type": "error", "message": "%s is incapacitated" % cid})
		return
	if not _crew_nodes.has(cid):
		Server.send_to_peer(peer_id, {"type": "error", "message": "no node for crew member %s" % cid})
		return
	var path: Array[Vector2i] = GameState.grid.find_path(c["cell"], dest)
	if path.is_empty():
		Server.send_to_peer(peer_id, {"type": "error", "message": "no path to (%d,%d)" % [dest.x, dest.y]})
		return
	GameState.crew[cid]["station"] = ""          # only cleared after path is confirmed
	_crew_nodes[cid].set_destination(path)
	var eta: float = float(path.size()) / 2.0
	Server.send_to_peer(peer_id, {"type": "ack", "action": "move_crew", "peer_id": peer_id, "status": "walking", "crew_id": cid, "eta_seconds": eta})

func _cmd_get_crew_status(peer_id: int) -> void:
	var result: Array = []
	for cid in GameState.crew:
		var c: Dictionary = GameState.crew[cid]
		result.append({
			"id": c["id"], "name": c["name"],
			"hp": c["hp"], "hp_max": c["hp_max"],
			"cell": {"col": c["cell"].x, "row": c["cell"].y},
			"station": c["station"], "task": c["task"],
			"skills": c["skills"]
		})
	Server.send_to_peer(peer_id, {"type": "ack", "action": "get_crew_status", "peer_id": peer_id, "crew": result})

func _cmd_get_station_status(peer_id: int) -> void:
	var result: Array = []
	for sid in GameState.stations:
		var st: Dictionary = GameState.stations[sid]
		result.append({
			"id": st["id"], "name": st["name"],
			"hp": st["hp"], "hp_max": st["hp_max"],
			"effectiveness_pct": GameState.effectiveness_pct(sid),
			"crewed_by": GameState.crewed_by(sid),
			"current_action": st["current_action"],
			"cooldown_remaining": st["cooldown_remaining"]
		})
	Server.send_to_peer(peer_id, {"type": "ack", "action": "get_station_status", "peer_id": peer_id, "stations": result})

func _cmd_get_ship_state(peer_id: int) -> void:
	Server.send_to_peer(peer_id, {
		"type": "ack", "action": "get_ship_state", "peer_id": peer_id,
		"hull_hp": GameState.hull_hp,
		"armor": GameState.armor,
		"shields": GameState.shields,
		"position": {"x": GameState.position_km.x, "y": GameState.position_km.y},
		"heading_deg": GameState.heading_deg,
		"speed_kms": GameState.speed_kms,
		"stealth_current": ExteriorSim.get_stealth_current(),
		"power": {"total": GameState.power_total, "used": GameState.power_used()}
	})

const EXTERIOR_STATIONS: Array = [
	"radar_room", "tactical", "comms",
	"silo_a", "silo_b", "direct_fire", "point_defence"
]

func _cmd_station_action(peer_id: int, data: Dictionary) -> void:
	var sid: String = data.get("station_id", "")
	if sid in EXTERIOR_STATIONS:
		return  # ExteriorSim handles these; no response from InteriorView
	var action: String = data.get("action", "")
	if not GameState.stations.has(sid):
		Server.send_to_peer(peer_id, {"type": "error", "message": "unknown station_id: %s" % sid})
		return
	var st: Dictionary = GameState.stations[sid]
	var operator: String = GameState.crewed_by(sid)
	if operator == "":
		Server.send_to_peer(peer_id, {"type": "error", "message": "no crew at %s" % sid})
		return
	if st["hp"] == 0:
		Server.send_to_peer(peer_id, {"type": "error", "message": "%s is offline (hp=0)" % sid})
		return
	if st["cooldown_remaining"] > 0.0:
		Server.send_to_peer(peer_id, {"type": "error", "message": "%s on cooldown (%.1fs remaining)" % [sid, st["cooldown_remaining"]]})
		return
	match sid:
		"hangar":
			_action_hangar(peer_id, data, action)
		"shields_port", "shields_starboard":
			_action_shields(peer_id, data, action, sid)
		_:
			Server.send_to_peer(peer_id, {"type": "ack", "action": "station_action", "peer_id": peer_id, "station_id": sid, "status": "pending", "note": "requires exterior simulation (sub-plan 2)"})

func _action_hangar(peer_id: int, data: Dictionary, action: String) -> void:
	var reserve: Dictionary = GameState.magazine["reserve"]
	match action:
		"load":
			var silo_id: String = data.get("silo_id", "")
			var payload: String = data.get("payload", "")
			if not GameState.magazine.has(silo_id):
				Server.send_to_peer(peer_id, {"type": "error", "message": "unknown silo_id: %s" % silo_id})
				return
			if GameState.magazine[silo_id] != "":
				Server.send_to_peer(peer_id, {"type": "error", "message": "%s already loaded with %s" % [silo_id, GameState.magazine[silo_id]]})
				return
			if not reserve.has(payload) or reserve[payload] <= 0:
				Server.send_to_peer(peer_id, {"type": "error", "message": "no %s in reserve" % payload})
				return
			reserve[payload] -= 1
			GameState.magazine[silo_id] = payload
			GameState.stations["hangar"]["cooldown_remaining"] = 5.0
			GameState.stations["hangar"]["current_action"] = "loading"
			Server.send_to_peer(peer_id, {"type": "ack", "action": "station_action", "peer_id": peer_id, "station_id": "hangar", "action_taken": "load", "silo_id": silo_id, "payload": payload, "status": "ok", "reserve": reserve})
		"unload":
			var silo_id: String = data.get("silo_id", "")
			if not GameState.magazine.has(silo_id):
				Server.send_to_peer(peer_id, {"type": "error", "message": "unknown silo_id: %s" % silo_id})
				return
			var payload: String = GameState.magazine[silo_id]
			if payload == "":
				Server.send_to_peer(peer_id, {"type": "error", "message": "%s is already empty" % silo_id})
				return
			GameState.magazine[silo_id] = ""
			reserve[payload] = reserve.get(payload, 0) + 1
			GameState.stations["hangar"]["cooldown_remaining"] = 3.0
			GameState.stations["hangar"]["current_action"] = "unloading"
			Server.send_to_peer(peer_id, {"type": "ack", "action": "station_action", "peer_id": peer_id, "station_id": "hangar", "action_taken": "unload", "silo_id": silo_id, "status": "ok", "reserve": reserve})
		_:
			Server.send_to_peer(peer_id, {"type": "error", "message": "unknown hangar action: %s" % action})

func _on_player_hit(attacker_pos: Vector2, base_damage: int) -> void:
	var net_damage := maxi(0, base_damage - GameState.armor)
	GameState.hull_hp = maxi(0, GameState.hull_hp - net_damage)
	var hit_cell := _random_hit_cell(attacker_pos)
	print("InteriorView: player hull hit at (%d,%d), -%d HP (net), hull=%d" % [hit_cell.x, hit_cell.y, net_damage, GameState.hull_hp])

	# Station damage on hit cell
	for sid in STATION_RECTS:
		var sr: Rect2i = STATION_RECTS[sid]
		if sr.has_point(hit_cell):
			GameState.stations[sid]["hp"] = maxi(0, GameState.stations[sid]["hp"] - 80)
			print("InteriorView: %s takes 80 damage, hp=%d" % [sid, GameState.stations[sid]["hp"]])
			break

	# Crew on hit cell take 50 HP damage
	for cid in GameState.crew:
		var c: Dictionary = GameState.crew[cid]
		if c["hp"] > 0 and c["cell"] == hit_cell:
			GameState.crew[cid]["hp"] = maxi(0, c["hp"] - 50)
			print("InteriorView: %s takes 50 damage from hit, hp=%d" % [cid, GameState.crew[cid]["hp"]])

	ExteriorSim.check_player_game_over()

func _random_hit_cell(attacker_pos: Vector2) -> Vector2i:
	var dx := attacker_pos.x - GameState.position_km.x
	var dy := attacker_pos.y - GameState.position_km.y
	var abs_bearing := fmod(rad_to_deg(atan2(dx, dy)) + 360.0, 360.0)
	var rel := fmod(abs_bearing - GameState.heading_deg + 360.0, 360.0)
	var col_min: int; var col_max: int; var row_min: int; var row_max: int
	if rel < 45.0 or rel >= 315.0:   # fore
		col_min = 1; col_max = 10; row_min = 1; row_max = 4
	elif rel < 135.0:                 # starboard
		col_min = 8; col_max = 10; row_min = 1; row_max = 16
	elif rel < 225.0:                 # aft
		col_min = 1; col_max = 10; row_min = 13; row_max = 16
	else:                             # port
		col_min = 1; col_max = 3; row_min = 1; row_max = 16
	for _attempt in range(20):
		var col := col_min + randi() % (col_max - col_min + 1)
		var row := row_min + randi() % (row_max - row_min + 1)
		var cell := Vector2i(col, row)
		if GameState.grid.is_floor(cell):
			return cell
	return Vector2i(5, 9)  # fallback: hangar centre

func _action_shields(peer_id: int, data: Dictionary, action: String, sid: String) -> void:
	if action != "set_distribution":
		Server.send_to_peer(peer_id, {"type": "error", "message": "unknown shields action: %s" % action})
		return
	var fore: int = int(data.get("fore", -1))
	var aft: int = int(data.get("aft", -1))
	var port: int = int(data.get("port", -1))
	var starboard: int = int(data.get("starboard", -1))
	if fore < 0 or aft < 0 or port < 0 or starboard < 0:
		Server.send_to_peer(peer_id, {"type": "error", "message": "all shield arcs must be >= 0"})
		return
	if fore + aft + port + starboard > 800:
		Server.send_to_peer(peer_id, {"type": "error", "message": "shield total %d exceeds max 800" % (fore + aft + port + starboard)})
		return
	GameState.shields = {"fore": fore, "aft": aft, "port": port, "starboard": starboard}
	Server.send_to_peer(peer_id, {"type": "ack", "action": "station_action", "peer_id": peer_id, "station_id": sid, "action_taken": "set_distribution", "status": "ok", "shields": GameState.shields})
