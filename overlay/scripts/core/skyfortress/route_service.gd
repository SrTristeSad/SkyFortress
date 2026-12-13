extends RefCounted
## Reuse the original budgeted A* and link index without altering underground rules.
const Grid = preload("res://scripts/core/skyfortress/structural_grid.gd")
const Links = preload("res://scripts/core/map/vertical_links.gd")
const Request = preload("res://scripts/core/skyfortress/route_request.gd")
var _grid: Grid
var _links: Links
var _revision: int = -1

func _init(grid: Grid) -> void:
	_grid = grid

func links() -> Links:
	if _revision != _grid.revision():
		var size := _grid.dimensions()
		_links = Links.new(size.x, size.y, size.z, _grid.walkable, _grid.link_flags)
		_revision = _grid.revision()
	return _links

func request(start: Vector3i, target: Vector3i) -> Request:
	return Request.new(_grid, start, target, links())
