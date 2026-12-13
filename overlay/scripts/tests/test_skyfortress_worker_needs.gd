extends SceneTree
const Grid = preload("res://scripts/core/skyfortress/structural_grid.gd")
const Sim = preload("res://scripts/core/skyfortress/worker_simulation.gd")
var failed := false

func expect(condition: bool, message: String) -> void:
	if not condition:
		failed = true
		push_error(message)

func _initialize() -> void:
	var ground: Array[Vector2i] = [Vector2i(0,0), Vector2i(1,0), Vector2i(2,0), Vector2i(3,0)]
	var grid := Grid.new(Vector3i(4,2,3), ground)
	var sim := Sim.new(grid)
	sim.add_worker("a", Vector3i(0,0,0))
	var actor: Dictionary = sim.actors[0]
	var food := sim.items.place_new_ground_item("meal", 2, Vector3i(1,0,0))
	sim.needs.register_source("water", Vector3i(2,0,0))
	sim.needs.register_source("rest", Vector3i(3,0,0))
	expect(actor["needs"]["food"] == 100, "original needs initialized")
	actor["needs"]["food"] = 5
	for i in 100:
		sim.tick()
		if actor["needs"]["food"] > 25:
			break
	expect(actor["needs"]["food"] > 25 and sim.items.item_lookup(food)["count"] == 1, "one physical meal eaten")
	actor["needs"]["water"] = 5
	for i in 100:
		sim.tick()
		if actor["needs"]["water"] > 25:
			break
	expect(actor["needs"]["water"] > 25, "water restored")
	actor["needs"]["rest"] = 5
	var ticks := 0
	for i in 200:
		sim.tick()
		ticks += 1
		if actor["needs"]["rest"] > 25:
			break
	expect(actor["needs"]["rest"] > 25 and ticks >= 60, "sleep takes original work duration")
	expect(sim.scheduler.queue.get_reservation_table().snapshot().is_empty(), "need reservations released")
	sim.needs.remove_source("water", Vector3i(2,0,0))
	actor["needs"]["water"] = 5
	for i in 20:
		sim.tick()
	expect(sim.needs.reasons.get("a", "") == "need_unmet:water", "unavailable source is reported")
	sim.dispose()
	if failed:
		quit(1)
	else:
		print("test_skyfortress_worker_needs: PASS")
		quit(0)
