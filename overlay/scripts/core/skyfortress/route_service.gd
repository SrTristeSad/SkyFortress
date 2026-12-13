extends RefCounted
## Reuse the original budgeted A* and link index without altering underground rules.
const Grid = preload("res://scripts/core/skyfortress/structural_grid.gd")
const Links = preload("res://scripts/core/map/vertical_links.gd")
const Request = preload("res://scripts/core/skyfortress/route_request.gd")
const Regions = preload("res://scripts/core/map/regions.gd")
var _grid: Grid
var _links: Links
var _regions: Regions
var _revision: int = -1

func _init(grid: Grid) -> void:
	_grid = grid

func _refresh() -> void:
	if _revision == _grid.revision():
		return
	var size := _grid.dimensions()
	_regions = Regions.new(size.x, size.y, _surface_passable, PackedByteArray(), size.z, _grid.walkable, _grid.link_flags)
	_links = _regions.vertical_links()
	_revision = _grid.revision()

func _surface_passable(x: int, y: int) -> bool:
	return _grid.walkable(Vector3i(x,y,0))

func links() -> Links:
	_refresh()
	return _links

## Strict endpoint connectivity, unlike RegionMap.reachable which accepts
## impassable job targets. All our movement goals must be standing cells.
func reachable(from: Vector3i, target: Vector3i) -> bool:
	_refresh()
	var component := _regions.component_of(from)
	return component != 0 and _regions.component_of(target) == component

func request(start: Vector3i, target: Vector3i) -> Request:
	return Request.new(_grid, start, target, links())
