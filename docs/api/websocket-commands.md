# WebSocket Command API

All messages use JSON over WebSocket on port **9001**.

**Envelope format:**
```json
{"type": "command", "action": "ACTION", "data": {...}}
```

Successful responses use `"type": "ack"`. Errors use `"type": "error"` with a `"message"` field.

---

## Crew Commands

### `assign_crew`
Move a crew member to their station cell and assign them to operate it.

```json
{"type":"command","action":"assign_crew","data":{"crew_id":"chen","station_id":"tactical"}}
```

**Response:**
```json
{"type":"ack","action":"assign_crew","status":"walking","crew_id":"chen","station_id":"tactical","eta_seconds":4.2}
// or status:"arrived" if already at the station cell
```

---

### `move_crew`
Move a crew member to an arbitrary grid cell (unassigns them from current station).

```json
{"type":"command","action":"move_crew","data":{"crew_id":"patel","cell":{"col":5,"row":7}}}
```

**Response:**
```json
{"type":"ack","action":"move_crew","status":"walking","crew_id":"patel","eta_seconds":2.1}
```

---

## Query Commands

### `get_crew_status`
Returns the full state of all crew members.

```json
{"type":"command","action":"get_crew_status","data":{}}
```

**Response:** Array of crew objects with `id`, `name`, `hp`, `hp_max`, `cell` (`{col, row}`), `station`, `task`, `skills`.

---

### `get_station_status`
Returns the state of all stations.

```json
{"type":"command","action":"get_station_status","data":{}}
```

**Response:** Array of station objects with `id`, `name`, `hp`, `hp_max`, `effectiveness_pct`, `crewed_by`, `current_action`, `cooldown_remaining`.

---

### `get_ship_state`
Returns the ship's exterior and status values.

```json
{"type":"command","action":"get_ship_state","data":{}}
```

**Response fields:** `hull_hp`, `armor`, `shields` (`{fore, aft, port, starboard}`), `position` (`{x, y}` in km), `heading_deg`, `speed_kms`, `stealth_current`, `power` (`{total, used}`).

---

### `get_radar_returns`
Returns the last passive scan result (updated every 1 second).

```json
{"type":"command","action":"get_radar_returns","data":{}}
```

**Response:** `contacts` array. Each contact: `id`, `bearing_deg`, `position_estimate` (`{x, y}`), `error_radius_km`, `last_updated_sec`.

`bearing_deg` is **relative to ship heading**: 0° = dead ahead, 90° = starboard, 180° = astern, 270° = port.

Error radius scales linearly with distance — contacts close to the ship have smaller uncertainty than contacts at max radar range.

---

### `get_exterior_state`
Returns all active missiles and decoys.

```json
{"type":"command","action":"get_exterior_state","data":{}}
```

**Response:** `missiles` and `decoys` arrays.

Missile fields: `id`, `position` (`{x, y}`), `heading_deg`, `state` (`flying`/`terminal`/`detonated`), `hp`.

Decoy fields: `id`, `position` (`{x, y}`), `time_remaining`, `hp`.

---

## Ship-Level Commands

### `set_heading`
Sets the ship's heading. Takes effect immediately in the exterior simulation.

```json
{"type":"command","action":"set_heading","data":{"heading_deg":215}}
```

**Response:** `{"type":"ack","action":"set_heading","heading_deg":215,"status":"ok"}`

---

### `set_speed`
Sets the ship's speed in km/s. Clamped to 0.0–0.25.

```json
{"type":"command","action":"set_speed","data":{"speed_kms":0.15}}
```

**Response:** `{"type":"ack","action":"set_speed","speed_kms":0.15,"status":"ok"}`

---

## Station Actions

All station actions use the envelope:
```json
{"type":"command","action":"station_action","data":{"station_id":"STATION","action":"ACTION",...}}
```

---

### Radar Room — `active_scan`
Performs an active radar sweep in a cone. Requires crew at `radar_room`. 10-second cooldown.

**Penalty:** Reduces stealth for 30 seconds (enemy more likely to detect you).

```json
{"type":"command","action":"station_action","data":{"station_id":"radar_room","action":"active_scan","bearing_deg":34,"cone_deg":30}}
```

`bearing_deg` is **relative to ship heading** (0° = ahead, 90° = starboard). The server converts it to world bearing internally.

**Response:** `contacts` array (same shape as `get_radar_returns` but also includes `displacement_estimate_tonnes: {min, max}`). `bearing_deg` in results is also relative to ship heading. Error radius scales with distance using active range (50 km).

---

### Tactical — `track_contact`
Begins tracking a radar contact. Requires crew at `tactical` and the contact to exist in passive radar returns. After 5 seconds of continuous tracking, a full dossier is returned.

```json
{"type":"command","action":"station_action","data":{"station_id":"tactical","action":"track_contact","contact_id":"contact_01"}}
```

**Response (tracking):** `{"status":"tracking","contact_id":"contact_01","eta_seconds":5.0,"operator_tactical_skill":7}`

**Response (dossier ready):** `{"status":"dossier_ready","dossier":{"class":"corvette","displacement_estimate":"420–580 tonnes","weapons_signatures":[...],"heading_deg":215,"speed_kms":0.13}}`

While tracking is active, the **Tactical station turns gold** in the interior view and the **enemy indicator turns gold** on the radar view.

---

### Hangar — `load`
Loads a payload from reserve into a silo. 5-second cooldown.

```json
{"type":"command","action":"station_action","data":{"station_id":"hangar","action":"load","silo_id":"silo_a","payload":"asm"}}
```

Valid payloads: `asm`, `decoy`.

---

### Hangar — `unload`
Unloads a silo back to reserve. 3-second cooldown.

```json
{"type":"command","action":"station_action","data":{"station_id":"hangar","action":"unload","silo_id":"silo_a"}}
```

---

### Shields — `set_distribution`
Redistributes shield HP across the four arcs. Total cannot exceed 800. Requires crew at `shields_port` or `shields_starboard`.

```json
{"type":"command","action":"station_action","data":{"station_id":"shields_port","action":"set_distribution","fore":200,"aft":100,"port":300,"starboard":200}}
```

---

### Comms — `transmit`
Requires crew at `comms`. Performs a skill roll (`rand(1,10) + command_skill`).

```json
{"type":"command","action":"station_action","data":{"station_id":"comms","action":"transmit","mode":"false_id"}}
```

Valid modes: `true_id`, `false_id`, `silence`.

**Response:** `{"action_taken":"transmit","mode":"false_id","roll":14,"cmd_skill":9,"outcome":"success_paused_20s","status":"ok"}`

| Mode | Threshold | Success outcome | Failure outcome |
|------|-----------|-----------------|-----------------|
| `true_id` | roll ≥ 8 | `success_standing_down` → game_over win | `failure_no_effect` |
| `false_id` | roll ≥ 12 | `success_paused_20s` (enemy pauses 20s) | `failure_enemy_alert` (enemy goes active) |
| `silence` | always | `silence_timer_started` (enemy goes active after 5s) | — |

---

### Silo A / Silo B — `fire`
Requires crew at `silo_a` or `silo_b`. Fires the loaded payload. `bearing_deg` is relative to ship heading.

```json
{"type":"command","action":"station_action","data":{"station_id":"silo_a","action":"fire","bearing_deg":34}}
```

**Response:** `{"action_taken":"fire","payload":"asm","spawn_id":1,"bearing_deg":34,"status":"ok"}`

Firing an ASM sets a 30-second stealth penalty (×0.800 multiplier).

---

### Direct Fire — `designate_target`
Requires crew at `direct_fire`. Auto-fires on 3s cooldown while target is within 15 km.

```json
{"type":"command","action":"station_action","data":{"station_id":"direct_fire","action":"designate_target","target_id":"enemy_ship_01"}}
```

**Response:** `{"action_taken":"designate_target","target_id":"enemy_ship_01","status":"ok"}`

Hit events broadcast: `{"type":"event","event":"direct_fire_hit","target":"enemy_ship_01","dist_km":8.3}`

---

### Point Defence — `designate_target`
Requires crew at `point_defence`. Auto-fires on 1s cooldown while target is within 8 km. Target must be a missile or decoy id (integer).

```json
{"type":"command","action":"station_action","data":{"station_id":"point_defence","action":"designate_target","target_id":1}}
```

**Response:** `{"action_taken":"designate_target","target_id":1,"status":"ok"}`

---

## Debug Commands

### `debug_teleport_enemy`
Moves the enemy ship to the specified world position (km).

```json
{"type":"command","action":"debug_teleport_enemy","data":{"x":10,"y":5}}
```

---

### `debug_spawn_missile`
Spawns a missile from the player ship at the given bearing.

```json
{"type":"command","action":"debug_spawn_missile","data":{"bearing_deg":63}}
```

---

## Stealth System

The player ship has a base stealth of **1.5×** — enemy detection ranges are divided by this value.

Stealth modifiers are **multiplicative** (cannot stack to zero):

| Event | Multiplier | Duration |
|-------|-----------|---------|
| Active radar scan | ×0.667 | 30 seconds |
| Missile launch | ×0.800 | 30 seconds |
| Speed > 80% max (>0.20 km/s) | ×0.867 | While active |
| Silent running (<0.05 km/s, no active systems) | ×1.200 | While active |

Current stealth value is included in `get_ship_state` as `stealth_current`.

---

## Coordinate System

- **Units:** km
- **X axis:** East (+) / West (−)
- **Y axis:** North (+) / South (−)
- **Absolute bearing:** 0° = North, clockwise (90° = East, 180° = South, 270° = West). Used internally and in debug commands.
- **Relative bearing** (used in all radar/scan outputs and `active_scan` input): 0° = dead ahead (ship heading), 90° = starboard, 180° = astern, 270° = port.
- **Player start:** (0, 0), heading 010°
- **Enemy start:** (20, 90) km, approximately absolute bearing 013° at ~92 km range

---

## Game Over

Broadcast to all connected peers when a win or loss condition is reached:

```json
{"type":"game_over","result":"win","reason":"enemy_destroyed"}
{"type":"game_over","result":"win","reason":"diplomatic_resolution"}
{"type":"game_over","result":"lose","reason":"ship_destroyed"}
```
