extends SceneTree
const Grid = preload("res://scripts/core/skyfortress/structural_grid.gd")
const Sim = preload("res://scripts/core/skyfortress/worker_simulation.gd")
const Resources = preload("res://scripts/core/skyfortress/natural_resources.gd")
var failed := false

func expect(condition: bool, message: String) -> void:
	if not condition:
		failed = true
		push_error(message)

func _initialize() -> void:
	var ground: Array[Vector2i] = []
	for x in 5:
		ground.append(Vector2i(x,0))
	var grid := Grid.new(Vector3i(5,2,3), ground)
	var tree := Vector3i(3,0,0)
	var rock := Vector3i(4,0,0)
	var store := Vector3i(0,0,0)
	var sim := Sim.new(grid)
	sim.add_worker("a", store)
	expect(sim.resources.add(tree, "tree"), "tree registered")
	expect(sim.resources.add(rock, "rock"), "rock registered")
	expect(sim.designate_harvest(tree), "tree designated")
	for i in 10:
		sim.tick()
	expect(sim.resources.get_node(tree)["remaining"] == 4, "no harvest without reachable stockpile")
	sim.add_stockpile(store)
	for i in 180:
		sim.tick()
		if not sim.items.get_items().is_empty():
			break
	var quantity := 0
	for item in sim.items.get_items():
		if item["kind"] == "wood" and item["x"] == store.x and item["y"] == store.y:
			quantity += int(item["count"])
	expect(quantity == 4, "worker harvests and transports four wood")
	expect(sim.resources.get_node(tree)["remaining"] == 0, "tree depleted")
	expect(not sim.designate_harvest(tree), "depleted tree rejects designation")
	expect(sim.scheduler.queue.get_reservation_table().snapshot().is_empty(), "job reservations released")
	var node := sim.resources.get_node(tree)
	sim.resources.advance(int(node["ready_at"]))
	expect(sim.resources.get_node(tree)["remaining"] == 4, "tree regrows after delay")
	expect(sim.resources.designate(rock), "rock designated")
	expect(sim.resources.harvest(rock, 4, 1000)["quantity"] == 4, "rock partial harvest")
	expect(sim.resources.designate(rock), "remaining rock designated")
	expect(sim.resources.harvest(rock, 4, 1001)["quantity"] == 2, "rock remaining quantity")
	sim.resources.advance(9999)
	expect(not sim.resources.available(rock), "rock does not regenerate")
	sim.dispose()
	if failed:
		quit(1)
	else:
		print("test_skyfortress_resources: PASS")
		quit(0)
