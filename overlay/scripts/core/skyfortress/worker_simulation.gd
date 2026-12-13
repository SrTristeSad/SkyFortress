extends RefCounted
## Headless construction slice. Uses original GlobalAssignment, JobQueue,
## ItemTable and ConstructionGiver. Owns only the above-ground execution glue.
const Grid = preload("res://scripts/core/skyfortress/structural_grid.gd")
const Orders = preload("res://scripts/core/skyfortress/construction_orders.gd")
const Routing = preload("res://scripts/core/skyfortress/route_service.gd")
const Request = preload("res://scripts/core/skyfortress/route_request.gd")
const Transfer = preload("res://scripts/core/skyfortress/material_transfer.gd")
const Planner = preload("res://scripts/core/skyfortress/construction_planner.gd")
const Scheduler = preload("res://scripts/core/scheduling/global_assignment.gd")
const Queue = preload("res://scripts/core/jobs/job_queue.gd")
const Items = preload("res://scripts/core/items/item_table.gd")
const Inventory = preload("res://scripts/core/actors/components/inventory.gd")
const Content = preload("res://scripts/core/content/content_registry.gd")
const STEP_TICKS := 4

var grid: Grid
var scheduler: Scheduler
var orders: Orders
var items: Items
var routing: Routing
var transfer: Transfer
var planner: Planner
var actors: Array[Dictionary] = []
var _stockpile: Dictionary = {}
var _legs: Dictionary = {}
var _tick: int = 0
var _revision: int
var _disposed: bool = false

func _init(topology: Grid, seed_value: int = 42) -> void:
	grid = topology
	_revision = grid.revision()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var content := Content.new()
	scheduler = Scheduler.new(rng, content)
	var ledger := scheduler.queue.get_reservation_table()
	orders = Orders.new(grid, ledger, _occupied)
	routing = Routing.new(grid)
	scheduler.links_of = routing.links
	items = Items.new(content, rng, _roster, Callable(), Callable(), _is_stockpile,
		scheduler.queue.get_reservation_table, Callable(), Callable())
	transfer = Transfer.new(grid, orders, items, ledger)
	planner = Planner.new(orders, items, ledger, _jobs, _is_stockpile, _submit_fetch, _submit_work)

func _roster() -> Array[Dictionary]:
	return actors

func _cell(actor: Dictionary) -> Vector3i:
	return Vector3i(actor["x"], actor["y"], actor.get("z", 0))

func _occupied(cell: Vector3i) -> bool:
	for actor in actors:
		if _cell(actor) == cell:
			return true
	return false

func add_worker(id: String, cell: Vector3i) -> bool:
	if id.is_empty() or not grid.walkable(cell) or _occupied(cell):
		return false
	for actor in actors:
		if actor["id"] == id:
			return false
	actors.append({"id": id, "kind": "colonist", "x": cell.x, "y": cell.y, "z": cell.z, "hands": [], "labourTable": {}})
	actors.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["id"] < b["id"])
	return true

func add_stockpile(cell: Vector3i) -> bool:
	if not grid.walkable(cell):
		return false
	_stockpile[cell] = true
	return true

func _is_stockpile(cell: Vector3i) -> bool:
	return _stockpile.has(cell) and grid.walkable(cell)

func _jobs() -> Array[Dictionary]:
	return scheduler.queue.get_jobs(false)

func _site_id(origin: Vector3i) -> String:
	for site in orders.list():
		if site["origin"] == origin:
			return site["id"]
	return ""

func _stands(origin: Vector3i) -> Array[Vector3i]:
	var result: Array[Vector3i] = []
	for offset in [Vector3i(0,-1,0), Vector3i(-1,0,0), Vector3i(1,0,0), Vector3i(0,1,0), Vector3i(0,0,-1), Vector3i(0,0,1)]:
		var cell: Vector3i = origin + offset
		if grid.walkable(cell):
			result.append(cell)
	return result

func _submit_fetch(origin: Vector3i, item_id: String, tile: Vector3i, tick_number: int) -> Dictionary:
	if _stands(origin).is_empty() or not grid.walkable(tile):
		return {"ok": false}
	var result := scheduler.submit(tile, Queue.Priority.NORMAL, tick_number, "site_fetch")
	if result["ok"]:
		scheduler.queue.attach_item(result["job_id"], item_id)
		scheduler.queue.attach_site(result["job_id"], origin)
	return result

func _submit_work(origin: Vector3i, tick_number: int) -> Dictionary:
	var stands := _stands(origin)
	if stands.is_empty():
		return {"ok": false}
	# Provisional deterministic stance; multiple candidates for assignment are
	# a future improvement. Delivery independently tries all valid stances.
	var result := scheduler.submit(stands[0], Queue.Priority.NORMAL, tick_number, "site_work")
	if result["ok"]:
		scheduler.queue.attach_site(result["job_id"], origin)
	return result

func _drop_hands(actor: Dictionary) -> void:
	var cell := _cell(actor)
	if not grid.walkable(cell):
		return # Retain inventory until a safe cell exists.
	for entry: Dictionary in Inventory.hands_snapshot(actor):
		items.place_new_ground_item(entry["kind"], entry["count"], cell)
	Inventory.clear_hands(actor)

func _finish(actor: Dictionary, job: Dictionary, completed: bool) -> void:
	var worker: String = actor["id"]
	var id: String = job["id"]
	var site_id := _site_id(job["site"])
	if not site_id.is_empty():
		orders.interrupt(site_id, worker)
	if not completed:
		_drop_hands(actor)
	scheduler.finish(id, "complete_job" if completed else "fail_job")
	_legs.erase(worker)

## The one host clock. No independent worker scheduler or material store.
func tick() -> void:
	if _disposed:
		return
	_tick += 1
	if grid.revision() != _revision:
		# Original pending searches may retain obsolete frontier data. Reset
		# them; active legs are rebuilt from each actual current cell.
		for actor in actors:
			scheduler.retire_worker(actor["id"])
		_legs.clear()
		_revision = grid.revision()
	# Remove unsupported empty plans; funded plans remain until a caller
	# supplies a safe refund cell. Never silently delete their materials.
	for site in orders.list():
		if grid.preview_build(site["origin"], site["kind"])["ok"]:
			continue
		var origin: Vector3i = site["origin"]
		var stands := _stands(origin)
		if not stands.is_empty():
			transfer.cancel_at(site["id"], stands[0])
	for job in _jobs():
		if _site_id(job["site"]).is_empty():
			for actor in actors:
				var assignment: Dictionary = scheduler.get_assignments().get(actor["id"], {})
				if assignment.get("job_id") == job["id"]:
					_drop_hands(actor)
					_legs.erase(actor["id"])
			scheduler.finish(job["id"], "cancel_job")
	planner.advance(_tick)
	var available: Array[Dictionary] = []
	for actor in actors:
		if grid.walkable(_cell(actor)):
			available.append(actor)
	scheduler.tick(_tick, available, grid.walkable, Vector3i.ZERO, grid.dimensions() - Vector3i.ONE)
	var assigned := scheduler.get_assignments()
	for actor in actors:
		var worker: String = actor["id"]
		if not assigned.has(worker):
			continue
		var job := scheduler.queue.get_job(assigned[worker]["job_id"])
		if not job.is_empty():
			_advance(actor, job)

func _advance(actor: Dictionary, job: Dictionary) -> void:
	var worker: String = actor["id"]
	var site_id := _site_id(job["site"])
	var origin: Vector3i = job["site"]
	if site_id.is_empty() or not grid.walkable(_cell(actor)):
		_finish(actor, job, false)
		return
	var delivering: bool = job["kind"] == "site_fetch" and job["cell"] != null
	var targets: Array[Vector3i] = []
	if delivering:
		targets = _stands(origin)
	else:
		targets.append(job["target"])
	if not _legs.has(worker):
		_legs[worker] = {"targets": targets, "index": 0, "request": null, "step": 1, "wait": 0}
	var leg: Dictionary = _legs[worker]
	if int(leg["index"]) >= leg["targets"].size():
		_finish(actor, job, false)
		return
	var goal: Vector3i = leg["targets"][leg["index"]]
	if _cell(actor) != goal:
		if leg["request"] == null:
			leg["request"] = routing.request(_cell(actor), goal)
		var request: Request = leg["request"]
		var status := request.resume()
		if status == "searching":
			return
		if status != "found":
			leg["index"] += 1
			leg["request"] = null
			return
		var path := request.path()
		var step: int = leg["step"]
		if step >= path.size() or not grid.walkable(path[step]):
			_finish(actor, job, false)
			return
		leg["wait"] += 1
		if int(leg["wait"]) < STEP_TICKS:
			return
		leg["wait"] = 0
		var next: Vector3i = path[step]
		actor["x"] = next.x
		actor["y"] = next.y
		actor["z"] = next.z
		leg["step"] += 1
		return
	if job["kind"] == "site_fetch":
		if not delivering:
			var picked := transfer.pick_up(site_id, job["id"], job["item_id"], actor)
			if not picked["ok"]:
				_finish(actor, job, false)
				return
			scheduler.queue.mark_site_fetch_delivering(job["id"])
			_legs.erase(worker)
			return
		var site := orders.get_site(site_id)
		var kind: String = site["required_materials"][0]["item"]
		var result := transfer.deliver(site_id, actor, kind)
		_finish(actor, job, result["ok"])
	else:
		if not orders.claim(site_id, worker):
			_finish(actor, job, false)
			return
		var result := orders.work_tick(site_id, worker, _cell(actor))
		if result.get("completed", false):
			_finish(actor, job, true)
		elif not result["ok"] and result.get("reason") != "actor_on_site":
			_finish(actor, job, false)

## Break callback ownership cycles once the headless host is finished.
func dispose() -> void:
	if _disposed:
		return
	_disposed = true
	_legs.clear()
	planner = null
	transfer = null
	items = null
	orders = null
	scheduler = null
	routing = null
