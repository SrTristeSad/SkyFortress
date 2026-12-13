extends RefCounted
const Grid = preload("res://scripts/core/skyfortress/structural_grid.gd")
const Search = preload("res://scripts/core/routing/route_search.gd")
const Links = preload("res://scripts/core/map/vertical_links.gd")
const INVALIDATED := "invalidated"

var _grid: Grid
var _revision: int
var _search: Search

func _init(grid: Grid, start: Vector3i, target: Vector3i, links: Links) -> void:
	_grid = grid
	_revision = grid.revision()
	_search = Search.new(start, target, grid.walkable, Vector3i.ZERO, grid.dimensions() - Vector3i.ONE)
	_search.set_vertical_links(links)

## Never continue or expose a route computed against an obsolete topology.
## A caller can issue a fresh request when this returns invalidated.
func status() -> String:
	if _revision != _grid.revision():
		return INVALIDATED
	return _search.get_status()

func resume() -> String:
	if status() == INVALIDATED:
		return INVALIDATED
	return _search.resume()

func path() -> Array[Vector3i]:
	if status() != Search.STATUS_FOUND:
		return []
	return _search.get_path()
