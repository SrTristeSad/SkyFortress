extends RefCounted
## Deterministic finite natural deposits. Items are produced only by harvest;
## the existing actor inventory and ItemTable own all transported goods.
const Grid = preload("res://scripts/core/skyfortress/structural_grid.gd")
const DEFINITIONS := {
	"tree": {"item": "wood", "capacity": 4, "work_ticks": 12, "regrow_ticks": 600},
	"rock": {"item": "stone", "capacity": 6, "work_ticks": 16, "regrow_ticks": 0},
	"bush": {"item": "food", "capacity": 3, "work_ticks": 8, "regrow_ticks": 300},
}
var _grid: Grid
var _nodes: Dictionary = {}
var _marked: Dictionary = {}

func _init(grid: Grid) -> void:
	_grid = grid

func add(cell: Vector3i, kind: String) -> bool:
	if not DEFINITIONS.has(kind) or not _grid.walkable(cell) or _nodes.has(cell):
		return false
	_nodes[cell] = {"kind": kind, "remaining": DEFINITIONS[kind]["capacity"], "ready_at": 0}
	return true

func get_node(cell: Vector3i) -> Dictionary:
	return _nodes.get(cell, {}).duplicate(true)

func protects(cell: Vector3i) -> bool:
	return _nodes.has(cell) and int(_nodes[cell]["remaining"]) > 0

func designate(cell: Vector3i) -> bool:
	if not available(cell):
		return false
	_marked[cell] = true
	return true

func cancel(cell: Vector3i) -> bool:
	return _marked.erase(cell)

func marked() -> Array[Vector3i]:
	var result: Array[Vector3i] = []
	result.assign(_marked.keys())
	result.sort_custom(func(a: Vector3i, b: Vector3i) -> bool:
		if a.z != b.z: return a.z < b.z
		if a.y != b.y: return a.y < b.y
		return a.x < b.x)
	return result

func is_marked(cell: Vector3i) -> bool:
	return _marked.has(cell)

func available(cell: Vector3i) -> bool:
	return _grid.walkable(cell) and _nodes.has(cell) and int(_nodes[cell]["remaining"]) > 0

func work_ticks(cell: Vector3i) -> int:
	if not _nodes.has(cell):
		return 0
	return int(DEFINITIONS[_nodes[cell]["kind"]]["work_ticks"])

## One batch per designation; capacity limits the batch, no duplicate yield.
func harvest(cell: Vector3i, capacity: int, tick: int) -> Dictionary:
	if not available(cell) or not is_marked(cell) or capacity <= 0:
		return {"ok": false}
	var node: Dictionary = _nodes[cell]
	var definition: Dictionary = DEFINITIONS[node["kind"]]
	var amount := mini(capacity, int(node["remaining"]))
	node["remaining"] -= amount
	_marked.erase(cell)
	if int(node["remaining"]) == 0 and int(definition["regrow_ticks"]) > 0:
		node["ready_at"] = tick + int(definition["regrow_ticks"])
	return {"ok": true, "kind": definition["item"], "quantity": amount}

func advance(tick: int) -> void:
	for cell: Vector3i in _nodes.keys():
		var node: Dictionary = _nodes[cell]
		if not _grid.walkable(cell):
			_marked.erase(cell)
			continue
		if int(node["remaining"]) == 0 and int(node["ready_at"]) > 0 and tick >= int(node["ready_at"]):
			node["remaining"] = DEFINITIONS[node["kind"]]["capacity"]
			node["ready_at"] = 0
