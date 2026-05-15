extends Node2D

const VIEW_PX: int = 460
const KM_RADIUS: float = 40.0
const PX_PER_KM: float = VIEW_PX / 2.0 / KM_RADIUS  # 5.75 px/km
const CENTER: Vector2 = Vector2(VIEW_PX / 2.0, VIEW_PX / 2.0)

func _process(_delta: float) -> void:
	queue_redraw()

func _draw() -> void:
	# Background
	draw_rect(Rect2(Vector2.ZERO, Vector2(VIEW_PX, VIEW_PX)), Color(0.02, 0.04, 0.06))

	# Range rings every 10km
	for ring_km in [10, 20, 30, 40]:
		draw_arc(CENTER, ring_km * PX_PER_KM, 0.0, TAU, 64, Color(0.1, 0.2, 0.1, 0.5), 1.0)

	var font := ThemeDB.fallback_font

	# Cardinal labels rotate with ship heading (up = ship heading direction).
	# Offsets are in world-km from player position.
	_draw_compass_label(font, "N",   Vector2(0.0,              KM_RADIUS - 3.0))
	_draw_compass_label(font, "090", Vector2(KM_RADIUS - 3.0,  0.0))
	_draw_compass_label(font, "S",   Vector2(0.0,             -(KM_RADIUS - 3.0)))
	_draw_compass_label(font, "270", Vector2(-(KM_RADIUS - 3.0), 0.0))

	# Heading readout
	draw_string(font, Vector2(VIEW_PX * 0.5 - 20.0, 14.0),
		"HDG %.0f°" % GameState.heading_deg,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(0.4, 0.7, 1.0))

	# Player ship — triangle pointing up = ship heading direction in heading-up mode
	draw_colored_polygon(PackedVector2Array([
		CENTER + Vector2(0, -10),
		CENTER + Vector2(7, 8),
		CENTER + Vector2(-7, 8)
	]), Color(0.3, 0.7, 1.0))

	# Radar contacts
	for c in ExteriorSim.radar_contacts:
		var est: Dictionary = c["position_estimate"]
		var sp := _world_to_screen(Vector2(float(est["x"]), float(est["y"])))
		var err_px: float = float(c["error_radius_km"]) * PX_PER_KM
		draw_arc(sp, err_px, 0.0, TAU, 32, Color(0.2, 0.8, 0.3, 0.4), 1.5)
		draw_circle(sp, 3.0, Color(0.2, 0.9, 0.3))
		draw_string(font, sp + Vector2(5, -5), str(c["id"]),
			HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color(0.4, 0.9, 0.4))

	# Missiles
	for m in ExteriorSim.missiles:
		if m["state"] == "detonated":
			continue
		var mp := _world_to_screen(m["position_km"])
		var mc := Color(1.0, 0.9, 0.1) if m["state"] == "flying" else Color(1.0, 0.4, 0.1)
		draw_circle(mp, 4.0, mc)

	# Decoys
	for d in ExteriorSim.decoys:
		draw_arc(_world_to_screen(d["position_km"]), 5.0, 0.0, TAU, 6, Color(0.1, 0.9, 0.9, 0.8), 1.5)

	# Enemy indicator (within 60km) — gold when dossier acquired, red otherwise
	if (GameState.position_km - (ExteriorSim.enemy["position_km"] as Vector2)).length() <= 60.0:
		var ep := _world_to_screen(ExteriorSim.enemy["position_km"])
		var ec: Color
		if not ExteriorSim._tactical_dossier.is_empty():
			ec = Color(0.9, 0.7, 0.1)      # gold = dossier acquired
		elif ExteriorSim.enemy["alert"] == "active":
			ec = Color(0.9, 0.1, 0.1)      # bright red = enemy alert
		else:
			ec = Color(0.5, 0.1, 0.1)      # dim red = passive
		draw_rect(Rect2(ep - Vector2(4, 4), Vector2(8, 8)), ec)

	# Scale bar: 10km
	var bar_len := 10.0 * PX_PER_KM
	draw_line(Vector2(10, VIEW_PX - 10), Vector2(10 + bar_len, VIEW_PX - 10), Color(0.5, 0.5, 0.5), 1.5)
	draw_string(font, Vector2(12, VIEW_PX - 14), "10 km",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color(0.5, 0.5, 0.5))

func _draw_compass_label(font: Font, label: String, world_offset_km: Vector2) -> void:
	var sp := _world_to_screen(GameState.position_km + world_offset_km)
	var tw: float = font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
	draw_string(font, sp + Vector2(-tw * 0.5, 4.0), label,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(0.4, 0.7, 0.4))

func _world_to_screen(world_km: Vector2) -> Vector2:
	var rel := world_km - GameState.position_km
	# Rotate so ship heading faces up (positive angle = counterclockwise in Godot).
	var rotated := rel.rotated(deg_to_rad(GameState.heading_deg))
	return CENTER + Vector2(rotated.x, -rotated.y) * PX_PER_KM