# Spaceship Scene Design

**Date:** 2026-05-07
**Project:** Server_Prototype (Godot 4.5)
**Phase:** Prototype

## Goal

Add a top-down 2D spaceship to the game that can be controlled by external AI agents via WebSocket. The ship has a status light showing connection state, physics-based thrust/turn movement, and a position query command.

## Architecture

Four files are created or modified:

| File | Change |
|------|--------|
| `scenes/ship/ship.tscn` | New — spaceship scene |
| `scenes/ship/ship.gd` | New — physics, status light, command handling |
| `autoload/server.gd` | Edit — add `send_to_peer()`, route unknown actions to signal instead of error |
| `main.tscn` | Edit — instantiate ship as child node |

### Data Flow

```
Browser / AI Agent
    │  {"type":"command","action":"move","data":{"throttle":1.0}}
    ▼
server.gd  ──signal: message_received(id, msg)──▶  ship.gd
                                                       │ handles move / turn / get_position
                                                       │ calls Server.send_to_peer(id, response)
    ▲                                                  │
    └──────────────────────────────────────────────────┘

Server.peer_connected / peer_disconnected ──▶ ship.gd (drives status light color)
```

## Ship Scene

**Node tree:**
```
CharacterBody2D  (ship.gd attached)
├── CollisionShape2D   — CapsuleShape2D, height 40px, radius 10px
├── Polygon2D          — triangle pointing right (+X = forward), ~40×24px
└── OmniLight2D        — status indicator, red by default
```

**Exported physics parameters:**
| Export | Default | Meaning |
|--------|---------|---------|
| `thrust` | `300.0` | Acceleration in px/s² at throttle = 1.0 |
| `turn_rate` | `3.0` | Rotation speed in radians/s at direction = 1.0 |
| `drag` | `0.98` | Velocity multiplier per frame (momentum / drift) |

**Control state** (set by commands, applied each `_physics_process`):
- `throttle: float` — −1.0 to 1.0 (negative = reverse thrust)
- `turn_dir: float` — −1.0 to 1.0 (negative = left, positive = right)

Ship spawns at screen centre facing right (rotation = 0). `transform.x` is the forward vector.

## Command API

All messages follow the existing `{"type": "command", "action": "...", "data": {}}` envelope.

### move
Sets `throttle`. Value is held each frame until a new `move` command changes it.
```json
// Request
{"type": "command", "action": "move", "data": {"throttle": 1.0}}
// Response
{"type": "ack", "action": "move", "peer_id": 1, "status": "ok"}
```

### turn
Sets `turn_dir`. Value is held each frame until a new `turn` command changes it.
```json
// Request
{"type": "command", "action": "turn", "data": {"direction": -1.0}}
// Response
{"type": "ack", "action": "turn", "peer_id": 1, "status": "ok"}
```

### get_position
Returns current world position, rotation (radians), and velocity vector.
```json
// Request
{"type": "command", "action": "get_position", "data": {}}
// Response
{"type": "ack", "action": "get_position", "peer_id": 1,
 "position": {"x": 320.0, "y": 240.0},
 "rotation": 0.52,
 "velocity": {"x": 150.0, "y": -30.0}}
```

## Status Light

`OmniLight2D` on the ship node reflects server connection state:

| State | Color | Energy |
|-------|-------|--------|
| No peers connected | Red `Color(1.0, 0.1, 0.1)` | 1.0 |
| Any peer connected | Green `Color(0.1, 1.0, 0.2)` | 1.0 |

`ship.gd` connects to `Server.peer_connected` and `Server.peer_disconnected` signals in `_ready()`. It tracks a `_peer_count` integer — increments on connect, decrements on disconnect, updates light when count crosses zero.

## Changes to server.gd

Two targeted edits only:

1. **Add `send_to_peer(id, msg)`** — public function so `ship.gd` can send responses without accessing internal `_peers` directly:
```gdscript
func send_to_peer(id: int, msg: Dictionary) -> void:
    if not _peers.has(id):
        return
    _peers[id]["ws"].send_text(JSON.stringify(msg))
```

2. **Stop erroring on unknown actions** — `_handle_message` currently sends error JSON for any action that isn't `ping`. Since `message_received` is already emitted in `_receive()` before `_handle_message()` runs, the fix is simply to remove the error response from the `_:` match arm. Unknown actions are silently ignored by the server; `ship.gd` handles them via the signal.

## main.tscn

Add `ship.tscn` as an instanced child of the root `Node`. No additional script on the root needed — `ship.gd` wires itself to `Server` signals in `_ready()`.

## Out of Scope

- Multiple ships
- Ship-to-ship collision
- World boundaries / wrapping
- Sprite art (Polygon2D placeholder only)
- `wss://` / authentication
