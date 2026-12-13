extends SceneTree
const Grid = preload("res://scripts/core/skyfortress/structural_grid.gd")
const Sim = preload("res://scripts/core/skyfortress/worker_simulation.gd")
const Route = preload("res://scripts/core/skyfortress/route_service.gd")
var failed := false

func expect(condition: bool, message: String) -> void:
	if not condition:
		failed = true
		push_error(message)

func _initialize() -> void:
	var ground: Array[Vector2i] = [Vector2i(0,0), Vector2i(1,0), Vector2i(2,0)]
	var grid := Grid.new(Vector3i(4,2,4), ground)
	var sim := Sim.new(grid)
	expect(sim.add_worker("a", Vector3i(2,0,0)), "worker added")
	sim.add_stockpile(Vector3i(0,0,0))
	var middle := Vector3i(1,0,0)
	var revision := grid.revision()
	expect(sim.orders.completion_guard.call(middle, "wall") == "worker_isolation", "reject sealed corridor")
	expect(grid.block_at(middle) == "" and grid.revision() == revision, "safety preview is read only")
	expect(sim.orders.completion_guard.call(Vector3i(0,0,0), "wall") == "stockpile_on_site", "protect stockpile")
	var route := Route.new(grid)
	expect(route.reachable(Vector3i(0,0,0), Vector3i(2,0,0)), "connected corridor")
	grid.build(middle, "wall")
	expect(not route.reachable(Vector3i(0,0,0), Vector3i(2,0,0)), "region cache refresh")
	grid.remove(middle)
	expect(route.reachable(Vector3i(0,0,0), Vector3i(2,0,0)), "reopened corridor")
	sim.dispose()
	var high := Grid.new(Vector3i(4,2,4), ground)
	high.build(Vector3i(1,0,0), "wall")
	high.build(Vector3i(1,0,1), "wall")
	var fall_sim := Sim.new(high)
	expect(fall_sim.add_worker("b", Vector3i(1,0,2)), "worker on top")
	high.remove(Vector3i(1,0,0))
	fall_sim.tick()
	expect(fall_sim.actors[0]["z"] == 0, "land at ground")
	expect(fall_sim.actors[0]["health"]["hp"] == 90, "two cell fall damage")
	expect(fall_sim.fall_events().size() == 1, "one fall event")
	high.remove_foundation(Vector2i(1,0))
	fall_sim.tick()
	expect(fall_sim.actors[0]["lost"] and fall_sim.actors[0]["health"]["dead"], "void fall terminal")
	fall_sim.tick()
	expect(fall_sim.fall_events().is_empty(), "no repeated fall events")
	fall_sim.dispose()
	if failed:
		quit(1)
	else:
		print("test_skyfortress_worker_safety: PASS")
		quit(0)
