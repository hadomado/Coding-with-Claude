class_name ShipGrid
extends RefCounted

const COLS: int = 12
const ROWS: int = 18

var _astar := AStar2D.new()
var _floor_cells: Dictionary = {}  # Vector2i -> true

func _init() -> void:
	_build_floor()
	_build_astar()

func _build_floor() -> void:
	# All cells rows 1–(ROWS-2), cols 1–(COLS-2) are floor (inside the hull)
	for col in range(1, COLS - 1):
		for row in range(1, ROWS - 1):
			_floor_cells[Vector2i(col, row)] = true

func _cell_to_id(cell: Vector2i) -> int:
	return cell.x * ROWS + cell.y

func _build_astar() -> void:
	for cell: Vector2i in _floor_cells.keys():
		_astar.add_point(_cell_to_id(cell), Vector2(float(cell.x), float(cell.y)))
	var dirs: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	for cell: Vector2i in _floor_cells.keys():
		for d in dirs:
			var nb: Vector2i = cell + d
			if _floor_cells.has(nb):
				var id_a: int = _cell_to_id(cell)
				var id_b: int = _cell_to_id(nb)
				if not _astar.are_points_connected(id_a, id_b):
					_astar.connect_points(id_a, id_b)

func find_path(from: Vector2i, to: Vector2i) -> Array[Vector2i]:
	if not is_floor(from) or not is_floor(to):
		return []
	var raw: PackedVector2Array = _astar.get_point_path(_cell_to_id(from), _cell_to_id(to))
	var result: Array[Vector2i] = []
	for p in raw:
		result.append(Vector2i(int(p.x), int(p.y)))
	return result

func is_floor(cell: Vector2i) -> bool:
	return _floor_cells.has(cell)

func cell_count() -> int:
	return _floor_cells.size()
