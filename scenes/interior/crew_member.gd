extends Node2D
class_name CrewMember

const WALK_SPEED: float = 2.0   # cells per second
const CELL_SIZE: float = 40.0
const GRID_OFFSET: Vector2 = Vector2(20.0, 20.0)

var crew_id: String = ""
var _path: Array[Vector2i] = []
var _cell: Vector2i = Vector2i(0, 0)

signal arrived(crew_id: String, cell: Vector2i)
signal cell_changed(crew_id: String, cell: Vector2i)

func init(id: String, start_cell: Vector2i) -> void:
	crew_id = id
	_cell = start_cell
	position = _cell_to_world(start_cell)
	if has_node("Label"):
		$Label.text = id

func set_destination(path: Array[Vector2i]) -> void:
	_path = path.duplicate()
	if _path.size() > 0 and _path[0] == _cell:
		_path.pop_front()

func _process(delta: float) -> void:
	if _path.is_empty():
		return
	var target_cell: Vector2i = _path[0]
	var target_pos: Vector2 = _cell_to_world(target_cell)
	var step: float = WALK_SPEED * CELL_SIZE * delta
	var dist: float = position.distance_to(target_pos)
	if dist <= step:
		position = target_pos
		_cell = target_cell
		cell_changed.emit(crew_id, _cell)
		_path.pop_front()
		if _path.is_empty():
			arrived.emit(crew_id, _cell)
	else:
		position += (target_pos - position).normalized() * step

func get_cell() -> Vector2i:
	return _cell

func _cell_to_world(cell: Vector2i) -> Vector2:
	return GRID_OFFSET + Vector2(cell.x * CELL_SIZE + CELL_SIZE * 0.5, cell.y * CELL_SIZE + CELL_SIZE * 0.5)
