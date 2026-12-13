extends SceneTree
const Grid = preload("res://scripts/core/skyfortress/structural_grid.gd")
const Routing = preload("res://scripts/core/skyfortress/route_service.gd")
var failed := false

func expect(condition: bool, message: String) -> void:
	if not condition:
		failed = true
		push_error(message)

func finish(request) -> String:
	for i in 100:
		var state: String = request.resume()
		if state != "searching":
			return state
	return "timeout"

func _initialize() -> void:
	var foundation: Array[Vector2i] = [Vector2i(0,0), Vector2i(1,0)]
	var grid := Grid.new(Vector3i(6,3,4), foundation)
	var base := Vector3i(1,0,0)
	var top := Vector3i(1,0,1)
	expect(not grid.build(Vector3i(5,0,1), "wall")["ok"], "floating wall rejected")
	expect(grid.revision() == 0, "rejected build leaves revision unchanged")
	expect(grid.preview_build(base, "wall")["ok"] and grid.block_at(base) == "", "preview is read only")
	expect(grid.build(base, "wall")["ok"], "grounded wall")
	expect(grid.build(top, "wall")["ok"], "stacked wall")
	expect(grid.build(Vector3i(2,0,1), "floor")["ok"], "floor cantilever one")
	expect(grid.build(Vector3i(3,0,1), "floor")["ok"], "floor cantilever two")
	expect(not grid.build(Vector3i(4,0,1), "floor")["ok"], "span limit")
	expect(not grid.build(base, "floor")["ok"], "occupied cell rejected")
	var removed := grid.remove(base)
	expect(removed["collapsed"].size() == 3, "dependent blocks collapse")
	expect(grid.blocks().is_empty(), "no unsupported survivors")
	expect(not grid.walkable(Vector3i(1,0,1)), "no walking on air")
	var stair := Vector3i(0,0,0)
	expect(grid.build(stair, "stair")["ok"], "grounded stair")
	expect(grid.build(base, "wall")["ok"], "landing support")
	var routing := Routing.new(grid)
	var target := Vector3i(1,0,1)
	var request := routing.request(stair, target)
	expect(finish(request) == "found", "original A star reaches upper floor")
	var expected: Array[Vector3i] = [stair, Vector3i(0,0,1), target]
	expect(request.path() == expected, "route uses stair and supported landing")
	var reverse := routing.request(target, stair)
	expect(finish(reverse) == "found", "bidirectional stairs")
	var rerun := routing.request(stair, target)
	expect(finish(rerun) == "found" and rerun.path() == expected, "deterministic route")
	var in_flight := routing.request(stair, target)
	grid.remove(stair)
	expect(request.status() == "invalidated" and request.path().is_empty(), "completed path invalidated")
	expect(in_flight.resume() == "invalidated", "pending search invalidated")
	expect(finish(routing.request(stair, target)) == "unreachable", "no vertical edge after stair removal")
	var terrain_loss := grid.remove_foundation(Vector2i(1,0))
	expect(terrain_loss["collapsed"].size() == 1 and grid.blocks().is_empty(), "foundation removal collapses wall")
	if failed:
		quit(1)
	else:
		print("test_skyfortress_structure: PASS")
		quit(0)
