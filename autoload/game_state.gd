extends Node

# crew: id → {id, name, hp, hp_max, cell, station, task, skills}
var crew: Dictionary = {
	"chen": {
		"id": "chen", "name": "Capt. Maya Chen",
		"hp": 100, "hp_max": 100,
		"cell": Vector2i(2, 1), "station": "bridge", "task": "commanding",
		"skills": {"piloting": 6, "sensors": 5, "tactical": 6, "weapons": 5,
				   "engineering": 4, "logistics": 3, "medical": 3, "command": 9}
	},
	"patel": {
		"id": "patel", "name": "Lt. Arjun Patel",
		"hp": 100, "hp_max": 100,
		"cell": Vector2i(3, 1), "station": "", "task": "standby",
		"skills": {"piloting": 9, "sensors": 5, "tactical": 7, "weapons": 4,
				   "engineering": 4, "logistics": 3, "medical": 2, "command": 5}
	},
	"tanaka": {
		"id": "tanaka", "name": "Lt. Yuki Tanaka",
		"hp": 100, "hp_max": 100,
		"cell": Vector2i(7, 4), "station": "radar_room", "task": "monitoring sensors",
		"skills": {"piloting": 3, "sensors": 9, "tactical": 6, "weapons": 3,
				   "engineering": 5, "logistics": 4, "medical": 3, "command": 4}
	},
	"webb": {
		"id": "webb", "name": "PO Marcus Webb",
		"hp": 100, "hp_max": 100,
		"cell": Vector2i(1, 14), "station": "point_defence", "task": "monitoring",
		"skills": {"piloting": 2, "sensors": 3, "tactical": 6, "weapons": 9,
				   "engineering": 4, "logistics": 5, "medical": 2, "command": 3}
	},
	"vasquez": {
		"id": "vasquez", "name": "CPO Rin Vasquez",
		"hp": 100, "hp_max": 100,
		"cell": Vector2i(5, 8), "station": "hangar", "task": "managing stores",
		"skills": {"piloting": 2, "sensors": 4, "tactical": 3, "weapons": 3,
				   "engineering": 9, "logistics": 7, "medical": 8, "command": 3}
	},
}

# stations: id → {id, name, hp, hp_max, crew_cell, skill, current_action, cooldown_remaining, power_cost}
var stations: Dictionary = {
	"bridge":            {"id": "bridge",            "name": "Bridge",        "hp": 200, "hp_max": 200, "crew_cell": Vector2i(2, 1),  "skill": "command",     "current_action": "", "cooldown_remaining": 0.0, "power_cost": 10},
	"comms":             {"id": "comms",             "name": "Comms",         "hp": 150, "hp_max": 150, "crew_cell": Vector2i(7, 1),  "skill": "command",     "current_action": "", "cooldown_remaining": 0.0, "power_cost": 5},
	"tactical":          {"id": "tactical",          "name": "Tactical",      "hp": 150, "hp_max": 150, "crew_cell": Vector2i(2, 4),  "skill": "tactical",    "current_action": "", "cooldown_remaining": 0.0, "power_cost": 8},
	"radar_room":        {"id": "radar_room",        "name": "Radar Room",    "hp": 150, "hp_max": 150, "crew_cell": Vector2i(7, 4),  "skill": "sensors",     "current_action": "", "cooldown_remaining": 0.0, "power_cost": 15},
	"hangar":            {"id": "hangar",            "name": "Hangar",        "hp": 200, "hp_max": 200, "crew_cell": Vector2i(5, 8),  "skill": "logistics",   "current_action": "", "cooldown_remaining": 0.0, "power_cost": 10},
	"shields_port":      {"id": "shields_port",      "name": "Shields (P)",   "hp": 150, "hp_max": 150, "crew_cell": Vector2i(1, 11), "skill": "engineering", "current_action": "", "cooldown_remaining": 0.0, "power_cost": 8},
	"shields_starboard": {"id": "shields_starboard", "name": "Shields (S)",   "hp": 150, "hp_max": 150, "crew_cell": Vector2i(9, 11), "skill": "engineering", "current_action": "", "cooldown_remaining": 0.0, "power_cost": 8},
	"point_defence":     {"id": "point_defence",     "name": "Point Defence", "hp": 120, "hp_max": 120, "crew_cell": Vector2i(1, 14), "skill": "weapons",     "current_action": "", "cooldown_remaining": 0.0, "power_cost": 12},
	"silo_a":            {"id": "silo_a",            "name": "Silo A",        "hp": 150, "hp_max": 150, "crew_cell": Vector2i(3, 14), "skill": "weapons",     "current_action": "", "cooldown_remaining": 0.0, "power_cost": 5},
	"silo_b":            {"id": "silo_b",            "name": "Silo B",        "hp": 150, "hp_max": 150, "crew_cell": Vector2i(6, 14), "skill": "weapons",     "current_action": "", "cooldown_remaining": 0.0, "power_cost": 5},
	"direct_fire":       {"id": "direct_fire",       "name": "Direct Fire",   "hp": 120, "hp_max": 120, "crew_cell": Vector2i(8, 14), "skill": "weapons",     "current_action": "", "cooldown_remaining": 0.0, "power_cost": 15},
	"reactor":           {"id": "reactor",           "name": "Reactor",       "hp": 300, "hp_max": 300, "crew_cell": Vector2i(2, 16), "skill": "engineering", "current_action": "", "cooldown_remaining": 0.0, "power_cost": 0},
	"battery":           {"id": "battery",           "name": "Battery",       "hp": 200, "hp_max": 200, "crew_cell": Vector2i(7, 16), "skill": "engineering", "current_action": "", "cooldown_remaining": 0.0, "power_cost": 0},
	"ew_suite":          {"id": "ew_suite",          "name": "EW Suite",      "hp": 120, "hp_max": 120, "crew_cell": Vector2i(10, 16),"skill": "",            "current_action": "", "cooldown_remaining": 0.0, "power_cost": 10},
}

var hull_hp: int = 750
var armor: int = 20
var shields: Dictionary = {"fore": 200, "aft": 200, "port": 200, "starboard": 200}
var position_km: Vector2 = Vector2(0.0, 0.0)
var heading_deg: float = 10.0
var speed_kms: float = 0.05
var stealth_base: float = 1.5
var power_total: int = 100

# magazine: silo payloads + hangar reserve
var magazine: Dictionary = {
	"silo_a": "asm",
	"silo_b": "asm",
	"reserve": {"asm": 2, "decoy": 2}
}

var grid: ShipGrid

func _ready() -> void:
	grid = ShipGrid.new()
	print("GameState: initialized, grid cells=%d" % grid._floor_cells.size())
	var test_path: Array = grid.find_path(Vector2i(2, 1), Vector2i(7, 4))
	print("GameState: test path (2,1)→(7,4) = %d steps" % test_path.size())

func effectiveness_pct(station_id: String) -> int:
	if not stations.has(station_id):
		return 0
	var s: Dictionary = stations[station_id]
	if s["hp"] == 0:
		return 0
	var pct: float = float(s["hp"]) / float(s["hp_max"]) * 100.0
	if pct < 25.0:
		return 25
	elif pct < 50.0:
		return 50
	elif pct < 75.0:
		return 75
	else:
		return 100

func crewed_by(station_id: String) -> String:
	if not stations.has(station_id):
		return ""
	var station: Dictionary = stations[station_id]
	for cid in crew:
		var c: Dictionary = crew[cid]
		if c["station"] == station_id and c["cell"] == station["crew_cell"] and c["hp"] > 0:
			return cid
	return ""

func power_used() -> int:
	# O(crew * stations) — acceptable at prototype scale (5 crew × 14 stations)
	var used: int = 0
	for sid in stations:
		if crewed_by(sid) != "":
			used += stations[sid]["power_cost"]
	return used
