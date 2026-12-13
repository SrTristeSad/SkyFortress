extends SceneTree
const Grid = preload("res://scripts/core/skyfortress/structural_grid.gd")
const Orders = preload("res://scripts/core/skyfortress/construction_orders.gd")
const Reservations = preload("res://scripts/core/jobs/reservation_table.gd")
const Codec = preload("res://scripts/core/skyfortress/structure_codec.gd")
var failed := false
var occupied := false

func expect(condition: bool, message: String) -> void:
	if not condition:
		failed = true
		push_error(message)

func _initialize() -> void:
	var ground: Array[Vector2i] = [Vector2i(0,0), Vector2i(1,0), Vector2i(2,0)]
	var grid := Grid.new(Vector3i(4,4,4), ground)
	var ledger := Reservations.new()
	var orders := Orders.new(grid, ledger, func(_cell: Vector3i) -> bool: return occupied)
	var base := Vector3i(1,0,0)
	var worker_pos := Vector3i(0,0,0)
	var id: String = orders.submit(base, "wall")["site_id"]
	expect(not orders.submit(base, "floor")["ok"], "duplicate site blocked")
	expect(not orders.claim(id, "a"), "builder waits for materials")
	expect(orders.deposit(id, "wood", 9) == 0, "wrong material rejected")
	expect(orders.deposit(id, "stone", 9) == 2, "deposit capped to required amount")
	expect(orders.claim(id, "a"), "builder claim")
	expect(not orders.claim(id, "b"), "builder capacity")
	expect(not orders.work_tick(id, "a", Vector3i(3,3,0))["ok"], "distance validated")
	occupied = true
	expect(not orders.work_tick(id, "a", worker_pos)["ok"], "actor on site blocks work")
	occupied = false
	for i in 5:
		expect(orders.work_tick(id, "a", worker_pos)["ok"], "work accepted")
	expect(orders.interrupt(id, "a"), "interrupt releases worker")
	expect(orders.get_site(id)["progress"] == 5, "progress survives interruption")
	var second: String = orders.submit(Vector3i(2,0,0), "floor")["site_id"]
	orders.deposit(second, "wood", 1)
	expect(orders.claim(second, "a"), "worker released to another site")
	expect(not orders.claim(id, "a"), "worker cannot claim two sites")
	var refund := orders.cancel(second)
	expect(refund["refund"].size() == 1 and refund["refund"][0]["quantity"] == 1, "cancel refunds held materials")
	expect(not orders.cancel(second)["ok"], "no duplicate refund")
	expect(orders.claim(id, "a"), "resume after cancellation")
	for i in 15:
		var result := orders.work_tick(id, "a", worker_pos)
		expect(result["ok"], "resume work")
	expect(grid.block_at(base) == "wall" and orders.get_site(id).is_empty(), "site completed into block")
	expect(ledger.snapshot().is_empty(), "no orphan reservations")
	var upper := base + Vector3i(0,0,1)
	var upper_id: String = orders.submit(upper, "floor")["site_id"]
	orders.deposit(upper_id, "wood", 1)
	grid.remove(base)
	var cancelled := orders.reconcile()
	expect(cancelled.size() == 1 and cancelled[0]["refund"][0]["quantity"] == 1, "support loss cancels plan and refunds")
	expect(ledger.snapshot().is_empty(), "reconciliation clears reservations")
	grid.build(base, "wall")
	grid.build(upper, "wall")
	grid.build(Vector3i(0,0,1), "floor")
	var data := Codec.encode(grid)
	var restored := Codec.decode(data)
	expect(restored["ok"], "restore valid structure with floor before anchor")
	if restored["ok"]:
		expect(Codec.encode(restored["grid"]) == data, "checkpoint roundtrip")
	var invalid := data.duplicate(true)
	invalid["blocks"].append({"cell": Vector3i(3,3,3), "kind": "wall"})
	expect(not Codec.decode(invalid)["ok"], "unsupported saved block rejected")
	expect(Codec.encode(grid) == data, "invalid restore never mutates live grid")
	if failed:
		quit(1)
	else:
		print("test_skyfortress_construction_orders: PASS")
		quit(0)
