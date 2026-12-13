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
const Resources = preload("res://scripts/core/skyfortress/natural_resources.gd")
const HARVEST_JOB := "sky_harvest"
const STEP_TICKS := 4
const BLOCKED_TICKS := 16
const Health = preload("res://scripts/core/actors/components/health.gd")
const NeedsAdapter = preload("res://scripts/core/skyfortress/worker_needs.gd")

var grid: Grid
var scheduler: Scheduler
var orders: Orders
var items: Items
var routing: Routing
var transfer: Transfer
var planner: Planner
var needs: NeedsAdapter
var resources: Resources
var _harvest_deliveries: Dictionary = {}
var actors: Array[Dictionary] = []
var _stockpile: Dictionary = {}
var _legs: Dictionary = {}
var _tick: int = 0
var _revision: int
var _disposed: bool = false
var _fall_events: Array[Dictionary] = []
var _stance_cursor: Dictionary = {}

func _init(topology: Grid, seed_value: int = 42) -> void:
	grid = topology
	resources = Resources.new(grid)
	_revision = grid.revision()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var content := Content.new()
	scheduler = Scheduler.new(rng, content)
	var ledger := scheduler.queue.get_reservation_table()
	orders = Orders.new(grid, ledger, _occupied)
	orders.completion_guard = _construction_guard
	routing = Routing.new(grid)
	scheduler.links_of = routing.links
	items = Items.new(content, rng, _roster, Callable(), Callable(), _is_stockpile,
		scheduler.queue.get_reservation_table, Callable(), Callable())
	transfer = Transfer.new(grid, orders, items, ledger)
	planner = Planner.new(orders, items, ledger, _jobs, _is_stockpile, _submit_fetch, _submit_work)
	needs = NeedsAdapter.new(grid, routing, items, scheduler, content, _interrupt_for_need)

func _roster() -> Array[Dictionary]:
	return actors

func _cell(actor: Dictionary) -> Vector3i:
	return Vector3i(actor["x"], actor["y"], actor.get("z", 0))

func _occupied(cell: Vector3i) -> bool:
	for actor in actors:
		if not actor.get("lost", false) and _cell(actor) == cell:
			return true
	return false

func add_worker(id: String, cell: Vector3i) -> bool:
	if id.is_empty() or not grid.walkable(cell) or _occupied(cell):
		return false
	for actor in actors:
		if actor["id"] == id:
			return false
	actors.append({"id": id, "kind": "colonist", "x": cell.x, "y": cell.y, "z": cell.z, "hands": [], "labourTable": {}, "health": Health.build_full({"maxHp": 100}), "lost": false})
	needs.initialize_actor(actors.back())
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
	var reachable: Array[Vector3i] = []
	for stand in stands:
		for actor in actors:
			if not actor.get("lost", false) and routing.reachable(_cell(actor), stand):
				reachable.append(stand)
				break
	if reachable.is_empty():
		return {"ok": false}
	var cursor := int(_stance_cursor.get(origin, 0)) % reachable.size()
	var result := scheduler.submit(reachable[cursor], Queue.Priority.NORMAL, tick_number, "site_work")
	if result["ok"]:
		_stance_cursor[origin] = cursor + 1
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
	var site_id := _site_id(job["site"]) if job["kind"] in ["site_fetch", "site_work"] else ""
	if not site_id.is_empty():
		orders.interrupt(site_id, worker)
	if not completed and not NeedsAdapter.KIND.has(job["kind"]):
		_drop_hands(actor)
	scheduler.finish(id, "complete_job" if completed else "fail_job")
	_harvest_deliveries.erase(id)
	if NeedsAdapter.KIND.has(job["kind"]):
		needs.giver.resolve_job(id)
	_legs.erase(worker)

## The one host clock. No independent worker scheduler or material store.
func tick() -> void:
	if _disposed:
		return
	_tick += 1
	_fall_events.clear()
	_resolve_falls()
	if grid.revision() != _revision:
		# Original pending searches may retain obsolete frontier data. Reset
		# them; active legs are rebuilt from each actual current cell.
		for actor in actors:
			scheduler.retire_worker(actor["id"])
		_legs.clear()
		needs.topology_changed()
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
		if NeedsAdapter.KIND.has(job["kind"]):
			continue
		if job["kind"] == HARVEST_JOB:
			if not _harvest_deliveries.has(job["id"]) and (not resources.is_marked(job["target"]) or not resources.available(job["target"])):
				_cancel_harvest_job(job)
			continue
		if _site_id(job["site"]).is_empty():
			for actor in actors:
				var assignment: Dictionary = scheduler.get_assignments().get(actor["id"], {})
				if assignment.get("job_id") == job["id"]:
					_drop_hands(actor)
					_legs.erase(actor["id"])
			scheduler.finish(job["id"], "cancel_job")
	_advance_needs()
	resources.advance(_tick)
	_plan_harvests()
	planner.advance(_tick)
	var available: Array[Dictionary] = []
	var searching := needs.giver.searching_colonist_ids()
	for actor in actors:
		if not actor.get("lost", false) and grid.walkable(_cell(actor)) and not actor["id"] in searching:
			available.append(actor)
	scheduler.tick(_tick, available, grid.walkable, Vector3i.ZERO, grid.dimensions() - Vector3i.ONE,
		Callable(), Callable(), [], needs.giver.get_pending_assignments(), routing.reachable)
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
	var is_need := NeedsAdapter.KIND.has(job["kind"])
	var is_harvest: bool = job["kind"] == HARVEST_JOB
	var is_site := not is_need and not is_harvest
	var site_id := _site_id(job["site"]) if is_site else ""
	var origin: Vector3i = job["site"] if is_site else job["target"]
	if (is_site and site_id.is_empty()) or actor.get("lost", false) or not grid.walkable(_cell(actor)):
		_finish(actor, job, false)
		return
	var delivering: bool = job["kind"] == "site_fetch" and job["cell"] != null
	var targets: Array[Vector3i] = []
	if is_harvest and _harvest_deliveries.has(job["id"]):
		targets = _reachable_stockpiles(_cell(actor))
	elif delivering:
		targets = _stands(origin).filter(func(cell: Vector3i) -> bool: return routing.reachable(_cell(actor), cell))
	else:
		targets.append(job["target"])
	if not _legs.has(worker):
		_legs[worker] = {"targets": targets, "index": 0, "request": null, "step": 1, "wait": 0, "blocked": 0}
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
			leg["step"] = 1
			leg["wait"] = 0
			leg["blocked"] = 0
			return
		var path := request.path()
		var step: int = leg["step"]
		if step >= path.size() or not grid.walkable(path[step]):
			_finish(actor, job, false)
			return
		var next: Vector3i = path[step]
		if _occupied(next):
			leg["blocked"] += 1
			if int(leg["blocked"]) >= BLOCKED_TICKS:
				_finish(actor, job, false)
			return
		leg["blocked"] = 0
		leg["wait"] += 1
		if int(leg["wait"]) < STEP_TICKS:
			return
		leg["wait"] = 0
		actor["x"] = next.x
		actor["y"] = next.y
		actor["z"] = next.z
		leg["step"] += 1
		return
	if is_harvest:
		_advance_harvest(actor, job, leg)
		return
	if is_need:
		if not needs.valid(job):
			_finish(actor, job, false)
			return
		if job["kind"] == "sleep":
			leg["rest_ticks"] = int(leg.get("rest_ticks", 0)) + 1
			if int(leg["rest_ticks"]) < NeedsAdapter.SLEEP_TICKS:
				return
		_finish(actor, job, needs.consume(actor, job))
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


func designate_harvest(cell: Vector3i) -> bool:
	return resources.designate(cell)

func _reachable_stockpiles(from: Vector3i) -> Array[Vector3i]:
	var result: Array[Vector3i] = []
	for cell: Vector3i in _stockpile:
		if _is_stockpile(cell) and routing.reachable(from, cell):
			result.append(cell)
	result.sort_custom(func(a: Vector3i, b: Vector3i) -> bool:
		var da := absi(a.x-from.x) + absi(a.y-from.y) + absi(a.z-from.z)
		var db := absi(b.x-from.x) + absi(b.y-from.y) + absi(b.z-from.z)
		if da != db: return da < db
		if a.z != b.z: return a.z < b.z
		if a.y != b.y: return a.y < b.y
		return a.x < b.x)
	return result

func _plan_harvests() -> void:
	var pending: Dictionary = {}
	for job in _jobs():
		if job["kind"] == HARVEST_JOB and job["status"] in ["queued", "active"]:
			pending[job["target"]] = true
	for cell in resources.marked():
		if pending.has(cell) or not resources.available(cell):
			continue
		if _reachable_stockpiles(cell).is_empty():
			continue
		scheduler.submit(cell, Queue.Priority.NORMAL, _tick, HARVEST_JOB)

func _cancel_harvest_job(job: Dictionary) -> void:
	var assigned := scheduler.get_assignments()
	for actor in actors:
		if assigned.get(actor["id"], {}).get("job_id") == job["id"]:
			_finish(actor, job, false)
			return
	scheduler.finish(job["id"], "cancel_job")
	_harvest_deliveries.erase(job["id"])

func _advance_harvest(actor: Dictionary, job: Dictionary, leg: Dictionary) -> void:
	var job_id: String = job["id"]
	if _harvest_deliveries.has(job_id):
		if not _is_stockpile(_cell(actor)):
			_finish(actor, job, false)
			return
		_drop_hands(actor)
		_finish(actor, job, true)
		return
	var target: Vector3i = job["target"]
	if not resources.available(target) or not resources.is_marked(target):
		_finish(actor, job, false)
		return
	if _reachable_stockpiles(target).is_empty():
		_finish(actor, job, false)
		return
	leg["harvest_ticks"] = int(leg.get("harvest_ticks", 0)) + 1
	if int(leg["harvest_ticks"]) < resources.work_ticks(target):
		return
	var result := resources.harvest(target, Inventory.free_capacity(actor), _tick)
	if not result["ok"]:
		_finish(actor, job, false)
		return
	Inventory.add_to_hands(actor, result["kind"], result["quantity"])
	_harvest_deliveries[job_id] = true
	_legs.erase(actor["id"])

## Needs run on the same tick as construction. Original NeedGiver controls
## thresholds, source ranking, backoff, and exclusive worker commitments.
func _interrupt_for_need(actor: Dictionary) -> void:
	var assignment: Dictionary = scheduler.get_assignments().get(actor["id"], {})
	if assignment.is_empty():
		return
	var job := scheduler.queue.get_job(assignment["job_id"])
	if not job.is_empty() and not NeedsAdapter.KIND.has(job["kind"]):
		_finish(actor, job, false)
	actor["work"] = null

func _advance_needs() -> void:
	var living: Array[Dictionary] = []
	var roster: Dictionary = {}
	var assignments := scheduler.get_assignments()
	for actor in actors:
		if actor.get("lost", false) or not grid.walkable(_cell(actor)):
			continue
		needs.decay(actor)
		var id: String = actor["id"]
		roster[id] = actor
		living.append(actor)
		# Existing tasks count as work for the original critical-need gate.
		actor["work"] = {"job_id": assignments[id]["job_id"]} if assignments.has(id) else null
	for worker in needs.giver.get_pending_assignments():
		var job_id := needs.giver.get_pending_job(worker)
		var job := scheduler.queue.get_job(job_id)
		if not roster.has(worker) or job.is_empty() or not job.get("status", "") in ["queued", "active"] or not needs.valid(job) or not routing.reachable(_cell(roster[worker]), job["target"]):
			if not job.is_empty() and job.get("status", "") in ["queued", "active"]:
				scheduler.finish(job_id, "cancel_job")
			_legs.erase(worker)
			needs.giver.resolve_job(job_id)
	needs.alerts.clear()
	needs.giver.advance(living, _tick)

## Reject a block that would cut a worker off from all previously reachable
## stockpiles. With no reachable stockpile, no new safety claim is made.
func _construction_guard(cell: Vector3i, kind: String) -> String:
	if resources.protects(cell):
		return "natural_resource_on_site"
	if kind == "stair":
		return ""
	if needs.protected_cell(cell):
		return "need_source_on_site"
	if _stockpile.has(cell):
		return "stockpile_on_site"
	var hypothetical: Grid = grid.with_block(cell, kind)
	if hypothetical == null:
		return "unsupported"
	var after := Routing.new(hypothetical)
	for actor in actors:
		if actor.get("lost", false):
			continue
		var position := _cell(actor)
		if not grid.walkable(position):
			continue
		var before_access := false
		var after_access := false
		for anchor: Vector3i in _stockpile:
			before_access = before_access or routing.reachable(position, anchor)
			after_access = after_access or after.reachable(position, anchor)
		if before_access and not after_access:
			return "worker_isolation"
	return ""

func fall_events() -> Array[Dictionary]:
	return _fall_events.duplicate(true)

## Resolve gravity before job assignment. A fall follows the same x/y column,
## cannot pass through a solid block, and never teleports to a distant island.
## Void victims are kept as terminal records (including their inventory).
func _resolve_falls() -> void:
	for actor in actors:
		if actor.get("lost", false) or grid.walkable(_cell(actor)):
			continue
		var start := _cell(actor)
		var worker: String = actor["id"]
		var assignment: Dictionary = scheduler.get_assignments().get(worker, {})
		if not assignment.is_empty():
			var job := scheduler.queue.get_job(assignment["job_id"])
			if not job.is_empty():
				_finish(actor, job, false)
		scheduler.retire_worker(worker)
		_legs.erase(worker)
		var landing := Vector3i(start.x, start.y, start.z - 1)
		var found := false
		while landing.z >= 0:
			if grid.walkable(landing):
				found = true
				break
			if not grid.block_at(landing).is_empty():
				break
			landing.z -= 1
		if found and _occupied(landing):
			continue
		var health: Dictionary = actor["health"]
		if found:
			var distance := start.z - landing.z
			actor["z"] = landing.z
			health["hp"] = int(health["hp"]) - maxi(0, distance - 1) * 10
			Health.clamp_bounds(health)
			actor["lost"] = health["dead"]
			_fall_events.append({"worker": worker, "from": start, "to": landing, "distance": distance, "lost": actor["lost"]})
			_drop_hands(actor)
		else:
			health["hp"] = 0
			Health.clamp_bounds(health)
			actor["lost"] = true
			_fall_events.append({"worker": worker, "from": start, "lost": true, "reason": "no_landing"})

## Break callback ownership cycles once the headless host is finished.
func dispose() -> void:
	if _disposed:
		return
	_disposed = true
	_legs.clear()
	needs.dispose()
	needs = null
	planner = null
	transfer = null
	items = null
	orders = null
	scheduler = null
	routing = null
