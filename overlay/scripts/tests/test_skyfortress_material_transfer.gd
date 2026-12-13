extends SceneTree
const Grid = preload("res://scripts/core/skyfortress/structural_grid.gd")
const Orders = preload("res://scripts/core/skyfortress/construction_orders.gd")
const Items = preload("res://scripts/core/items/item_table.gd")
const Content = preload("res://scripts/core/content/content_registry.gd")
const Inventory = preload("res://scripts/core/actors/components/inventory.gd")
const Reservations = preload("res://scripts/core/jobs/reservation_table.gd")
const Transfer = preload("res://scripts/core/skyfortress/material_transfer.gd")
const Planner = preload("res://scripts/core/skyfortress/construction_planner.gd")
var failed := false
var jobs: Array[Dictionary] = []

func expect(condition: bool, message: String) -> void:
	if not condition:
		failed = true
		push_error(message)

func submit_fetch(origin: Vector3i, item_id: String, tile: Vector3i, _tick: int) -> Dictionary:
	jobs.append({"kind": "site_fetch", "status": "queued", "site": origin, "item_id": item_id, "target": tile})
	return {"ok": true}

func submit_work(origin: Vector3i, _tick: int) -> Dictionary:
	jobs.append({"kind": "site_work", "status": "queued", "site": origin})
	return {"ok": true}

func _initialize() -> void:
	var foundation: Array[Vector2i] = [Vector2i(0,0), Vector2i(1,0), Vector2i(2,0)]
	var grid := Grid.new(Vector3i(4,3,3), foundation)
	var ledger := Reservations.new()
	var orders := Orders.new(grid, ledger, func(_cell: Vector3i) -> bool: return false)
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	var items := Items.new(Content.new(), rng, func() -> Array: return [],
		Callable(), Callable(), Callable(), func() -> Reservations: return ledger, Callable(), Callable())
	var transfer := Transfer.new(grid, orders, items, ledger)
	var source := Vector3i(0,0,0)
	var target := Vector3i(2,0,0)
	var item_id := items.place_new_ground_item("stone", 5, source)
	var id: String = orders.submit(target, "wall")["site_id"]
	var actor := {"id": "a", "x": 0, "y": 0, "z": 0, "hands": []}
	var planner := Planner.new(orders, items, ledger, func() -> Array: return jobs,
		func(_cell: Vector3i) -> bool: return true, submit_fetch, submit_work)
	ledger.acquire("item:" + item_id, "other")
	planner.advance(0)
	expect(jobs.is_empty(), "reserved source not planned")
	expect(not transfer.pick_up(id, "fetch", item_id, actor)["ok"], "foreign reservation blocks pickup")
	ledger.release("item:" + item_id, "other")
	planner.advance(1)
	planner.advance(2)
	expect(jobs.size() == 1 and jobs[0]["kind"] == "site_fetch", "original giver queues exactly one fetch")
	ledger.acquire("item:" + item_id, "fetch")
	var picked := transfer.pick_up(id, "fetch", item_id, actor)
	expect(picked["ok"] and picked["quantity"] == 2, "pickup clamps to site demand")
	expect(items.item_lookup(item_id)["count"] == 3 and Inventory.count_of_kind(actor, "stone") == 2, "physical material conservation")
	expect(not transfer.pick_up(id, "fetch", item_id, actor)["ok"], "already carrying required amount")
	expect(not transfer.deliver(id, actor, "stone")["ok"], "delivery requires adjacent cell")
	actor["x"] = 1
	expect(transfer.deliver(id, actor, "stone")["ok"], "adjacent delivery")
	expect(not Inventory.is_carrying(actor), "hands debited")
	expect(not transfer.deliver(id, actor, "stone")["ok"], "no duplicate delivery")
	ledger.release_all("fetch")
	jobs.clear()
	planner.advance(3)
	planner.advance(4)
	expect(jobs.size() == 1 and jobs[0]["kind"] == "site_work", "original giver queues construction after delivery")
	expect(not transfer.cancel_at(id, Vector3i(3,2,2))["ok"], "unsafe refund rejected")
	var refund := transfer.cancel_at(id, Vector3i(1,0,0))
	expect(refund["ok"] and refund["item_ids"].size() == 1, "refund returned to ItemTable")
	if refund["ok"]:
		expect(items.item_lookup(refund["item_ids"][0])["count"] == 2, "refund exact amount")
	expect(not transfer.cancel_at(id, source)["ok"], "refund cannot repeat")
	expect(ledger.snapshot().is_empty(), "reservations cleared")
	if failed:
		quit(1)
	else:
		print("test_skyfortress_material_transfer: PASS")
		quit(0)
