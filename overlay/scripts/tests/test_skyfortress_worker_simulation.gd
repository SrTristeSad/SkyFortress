extends SceneTree
const Grid = preload("res://scripts/core/skyfortress/structural_grid.gd")
const Sim = preload("res://scripts/core/skyfortress/worker_simulation.gd")
const Inventory = preload("res://scripts/core/actors/components/inventory.gd")
var failed := false

func expect(ok: bool, message: String) -> void:
	if not ok:
		failed = true
		push_error(message)

func run_until(sim: Sim, target: Vector3i, kind: String) -> bool:
	for i in 400:
		sim.tick()
		if sim.grid.block_at(target) == kind:
			return true
	return false

func _initialize() -> void:
	var ground: Array[Vector2i] = []
	for y in 3:
		for x in 5:
			ground.append(Vector2i(x,y))
	var grid := Grid.new(Vector3i(5,3,4), ground)
	var sim := Sim.new(grid)
	expect(sim.add_worker("a", Vector3i(0,1,0)), "worker added")
	expect(sim.add_stockpile(Vector3i(0,0,0)), "stockpile added")
	var source := sim.items.place_new_ground_item("stone", 4, Vector3i(0,0,0))
	sim.items.place_new_ground_item("wood", 4, Vector3i(0,0,0))
	var base := Vector3i(3,1,0)
	expect(sim.orders.submit(base, "wall")["ok"], "wall submitted")
	expect(run_until(sim, base, "wall"), "original scheduler assigns fetching and building")
	expect(sim.items.item_lookup(source)["count"] == 2, "only required stone consumed")
	expect(not Inventory.is_carrying(sim.actors[0]), "hands empty after construction")
	expect(sim.scheduler.queue.get_reservation_table().snapshot().is_empty(), "job and site reservations released")
	var stair := Vector3i(3,0,0)
	expect(sim.orders.submit(stair, "stair")["ok"], "stair submitted")
	expect(run_until(sim, stair, "stair"), "worker builds stair")
	var upper := Vector3i(3,1,1)
	expect(sim.orders.submit(upper, "wall")["ok"], "upper wall submitted")
	expect(run_until(sim, upper, "wall"), "upper wall completed through vertical routing")
	expect(sim.scheduler.queue.get_reservation_table().snapshot().is_empty(), "no leaked reservations")
	sim.dispose()
	if failed:
		quit(1)
	else:
		print("test_skyfortress_worker_simulation: PASS")
		quit(0)
