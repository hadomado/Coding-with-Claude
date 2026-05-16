extends Node2D

const VIEW_PX: int = 460
const CENTER: Vector2 = Vector2(VIEW_PX / 2.0, VIEW_PX / 2.0)
const MIN_KM_RADIUS: float = 10.0
const MAX_KM_RADIUS: float = 120.0
const ZOOM_STEP: float = 0.15

var km_radius: float = 40.0

func _px_per_km() -> float:
	return (VIEW_PX / 2.0) / km_radius

func _process(_delta: float) -> void:
	queue_redraw()

func _unhandled_input(event: InputEvent) -> void:
	if not event is InputEventMouseButton:
		return
	var mb := event as InputEventMouseButton
	if not mb.pressed:
		return
	var local_pos := get_local_mouse_position()
	var in_view := Rect2(0.0, 0.0, float(VIEW_PX), float(VIEW_PX)).has_point(local_pos)
	match mb.button_index:
		MOUSE_BUTTON_WHEEL_UP:
			if in_view:
				km_radius = maxf(MIN_KM_RADIUS, km_radius / (1.0 + ZOOM_STEP))
		MOUSE_BUTTON_WHEEL_DOWN:
			if in_view:
				km_radius = minf(MAX_KM_RADIUS, km_radius * (1.0 + ZOOM_STEP))
		MOUSE_BUTTON_LEFT:
			if Rect2(float(VIEW_PX) - 56.0, 8.0, 22.0, 22.0).has_point(local_pos):
				km_radius = maxf(MIN_KM_RADIUS, km_radius / (1.0 + ZOOM_STEP * 2.0))
			elif Rect2(float(VIEW_PX) - 30.0, 8.0, 22.0, 22.0).has_point(local_pos):
				km_radius = minf(MAX_KM_RADIUS, km_radius * (1.0 + ZOOM_STEP * 2.0))

func _draw() -> void:
	var ppm := _px_per_km()

	# Background
	draw_rect(Rect2(Vector2.ZERO, Vector2(VIEW_PX, VIEW_PX)), Color(0.02, 0.04, 0.06))

	# Range rings at intervals sized to keep 3–6 rings visible
	var ring_step := _nice_ring_step()
	var ring_km := ring_step
	while ring_km <= km_radius + 0.01:
		draw_arc(CENTER, ring_km * ppm, 0.0, TAU, 64, Color(0.1, 0.2, 0.1, 0.5), 1.0)
		ring_km += ring_step

	var font := ThemeDB.fallback_font

	# Cardinal labels — placed at world-north/east/south/west offsets from ship, so
	# they rotate with the heading-up display (N drifts left as ship turns right, etc.)
	_draw_compass_label(font, "N", Vector2(0.0,               km_radius - 3.0), ppm)
	_draw_compass_label(font, "E", Vector2(km_radius - 3.0,   0.0),             ppm)
	_draw_compass_label(font, "S", Vector2(0.0,              -(km_radius - 3.0)), ppm)
	_draw_compass_label(font, "W", Vector2(-(km_radius - 3.0), 0.0),            ppm)

	# Heading readout
	draw_string(font, Vector2(VIEW_PX * 0.5 - 20.0, 14.0),
		"HDG %.0f°" % GameState.heading_deg,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(0.4, 0.7, 1.0))

	# Player ship — triangle pointing up = ship heading direction
	draw_colored_polygon(PackedVector2Array([
		CENTER + Vector2(0, -10),
		CENTER + Vector2(7, 8),
		CENTER + Vector2(-7, 8)
	]), Color(0.3, 0.7, 1.0))

	# Radar contacts — clip to visible radius
	for c in ExteriorSim.radar_contacts:
		var est: Dictionary = c["position_estimate"]
		var world_pos := Vector2(float(est["x"]), float(est["y"]))
		if (world_pos - GameState.position_km).length() > km_radius:
			continue
		var sp := _world_to_screen(world_pos, ppm)
		var err_px: float = float(c["error_radius_km"]) * ppm
		draw_arc(sp, err_px, 0.0, TAU, 32, Color(0.2, 0.8, 0.3, 0.4), 1.5)
		draw_circle(sp, 3.0, Color(0.2, 0.9, 0.3))
		draw_string(font, sp + Vector2(5, -5), str(c["id"]),
			HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color(0.4, 0.9, 0.4))

	# Missiles — clip to visible radius
	for m in ExteriorSim.missiles:
		if m["state"] == "detonated":
			continue
		var mpos: Vector2 = m["position_km"]
		if (mpos - GameState.position_km).length() > km_radius:
			continue
		var mp := _world_to_screen(mpos, ppm)
		var mc := Color(1.0, 0.9, 0.1) if m["state"] == "flying" else Color(1.0, 0.4, 0.1)
		draw_circle(mp, 4.0, mc)

	# Decoys — clip to visible radius
	for d in ExteriorSim.decoys:
		var dpos: Vector2 = d["position_km"]
		if (dpos - GameState.position_km).length() > km_radius:
			continue
		draw_arc(_world_to_screen(dpos, ppm), 5.0, 0.0, TAU, 6, Color(0.1, 0.9, 0.9, 0.8), 1.5)

	# Enemy indicator — shown if within 60km and within current view radius
	var enemy_pos: Vector2 = ExteriorSim.enemy["position_km"]
	var enemy_dist := (GameState.position_km - enemy_pos).length()
	if enemy_dist <= minf(60.0, km_radius):
		var ep := _world_to_screen(enemy_pos, ppm)
		var ec: Color
		if not ExteriorSim._tactical_dossier.is_empty():
			ec = Color(0.9, 0.7, 0.1)      # gold = dossier acquired
		elif ExteriorSim.enemy["alert"] == "active":
			ec = Color(0.9, 0.1, 0.1)      # bright red = enemy alert
		else:
			ec = Color(0.5, 0.1, 0.1)      # dim red = passive
		draw_rect(Rect2(ep - Vector2(4, 4), Vector2(8, 8)), ec)

	# Scale bar showing one ring-step distance
	var bar_len := ring_step * ppm
	draw_line(Vector2(10, VIEW_PX - 10), Vector2(10.0 + bar_len, VIEW_PX - 10), Color(0.5, 0.5, 0.5), 1.5)
	draw_string(font, Vector2(12, VIEW_PX - 14), "%g km" % ring_step,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color(0.5, 0.5, 0.5))

	_draw_zoom_buttons(font)

func _draw_zoom_buttons(font: Font) -> void:
	var btn_in := Rect2(float(VIEW_PX) - 56.0, 8.0, 22.0, 22.0)
	var btn_out := Rect2(float(VIEW_PX) - 30.0, 8.0, 22.0, 22.0)
	for btn: Rect2 in [btn_in, btn_out]:
		draw_rect(btn, Color(0.1, 0.2, 0.1, 0.8))
		draw_rect(btn, Color(0.3, 0.6, 0.3, 0.8), false, 1.0)
	draw_string(font, btn_in.position + Vector2(5, 16), "+",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.4, 0.9, 0.4))
	draw_string(font, btn_out.position + Vector2(6, 16), "−",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.4, 0.9, 0.4))

func _nice_ring_step() -> float:
	for s: float in [5.0, 10.0, 20.0, 25.0, 50.0, 100.0]:
		if km_radius / s <= 6.0:
			return s
	return 100.0

func _draw_compass_label(font: Font, label: String, world_offset_km: Vector2, ppm: float) -> void:
	var sp := _world_to_screen(GameState.position_km + world_offset_km, ppm)
	var tw: float = font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
	draw_string(font, sp + Vector2(-tw * 0.5, 4.0), label,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(0.4, 0.7, 0.4))

func _world_to_screen(world_km: Vector2, ppm: float) -> Vector2:
	var rel := world_km - GameState.position_km
	# Positive rotation = CCW in Godot; combined with Y-flip this produces heading-up display.
	var rotated := rel.rotated(deg_to_rad(GameState.heading_deg))
	return CENTER + Vector2(rotated.x, -rotated.y) * ppm
