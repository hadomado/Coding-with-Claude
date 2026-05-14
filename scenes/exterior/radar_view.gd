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

	# North label
	var font := ThemeDB.fallback_font
	draw_string(font, CENTER + Vector2(-4.0, -(KM_RADIUS * PX_PER_KM) + 14.0), "N",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0.4, 0.7, 0.4))

	# Player ship — filled triangle pointing North (up)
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

	# Enemy ship indicator (visible within 60km)
	var enemy_dist := ExteriorSim._distance(GameState.position_km, ExteriorSim.enemy["position_km"])
	if enemy_dist <= 60.0:
		var ep := _world_to_screen(ExteriorSim.enemy["position_km"])
		var ec := Color(0.9, 0.1, 0.1) if ExteriorSim.enemy["alert"] == "active" else Color(0.5, 0.1, 0.1)
		draw_rect(Rect2(ep - Vector2(4, 4), Vector2(8, 8)), ec)

	# Scale bar: 10km
	var bar_len := 10.0 * PX_PER_KM
	draw_line(Vector2(10, VIEW_PX - 10), Vector2(10 + bar_len, VIEW_PX - 10), Color(0.5, 0.5, 0.5), 1.5)
	draw_string(font, Vector2(12, VIEW_PX - 14), "10 km",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color(0.5, 0.5, 0.5))

func _world_to_screen(world_km: Vector2) -> Vector2:
	var rel := world_km - GameState.position_km
	return CENTER + Vector2(rel.x, -rel.y) * PX_PER_KM
