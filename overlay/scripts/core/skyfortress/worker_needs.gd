extends RefCounted
## Reuses original needs decay and NeedGiver. This adapter supplies 3D source
## discovery and physical effects; no independent job queue or worker selector.
const Needs = preload("res://scripts/core/actors/components/needs.gd")
const Giver = preload("res://scripts/core/jobs/givers/need_giver.gd")
const Tile = preload("res://scripts/core/map/tile_grid.gd")
const Grid = preload("res://scripts/core/skyfortress/structural_grid.gd")
const Routing = preload("res://scripts/core/skyfortress/route_service.gd")
const Items = preload("res://scripts/core/items/item_table.gd")
const Scheduler = preload("res://scripts/core/scheduling/global_assignment.gd")
const Content = preload("res://scripts/core/content/content_registry.gd")
const DAY_TICKS := 2200 # Deepholm content/calendar.json, pinned revision.
const SLEEP_TICKS := 60 # original sleep job work_ticks.
const KIND := {"eat_food": "food", "drink_water": "water", "sleep": "rest"}

var giver: Giver
var reasons: Dictionary = {}
var alerts: Array[Dictionary] = []
var _grid: Grid
var _routing: Routing
var _items: Items
var _scheduler: Scheduler
var _content: Content
var _interrupt: Callable
var _definitions: Dictionary = {}
var _rates: Dictionary = {}
var _sources := {"water": {}, "rest": {}}

func _init(grid: Grid, routing: Routing, items: Items, scheduler: Scheduler, content: Content, interrupt: Callable) -> void:
	_grid = grid
	_routing = routing
	_items = items
	_scheduler = scheduler
	_content = content
	_interrupt = interrupt
	for definition in content.list("needs"):
		_definitions[definition["kind"]] = definition
		_rates[definition["kind"]] = definition["rate_per_day"]
	_make_giver({})

func _make_giver(pending: Dictionary) -> void:
	giver = Giver.new(_definitions, 100, 10, 40, 1, _grid.dimensions() - Vector3i.ONE,
		_scheduler.queue.get_reservation_table(), _claimed, candidates, Tile.target_key,
		_routable, _scheduler.submit, _reason, _alert, _interrupt, _resume, _content,
		_routing.reachable, ranks)
	giver.links_of = _routing.links
	giver.restore_pending_assignments(pending)

func topology_changed() -> void:
	# Discard stale searches while preserving committed jobs. Backoff resets.
	_make_giver(giver.get_pending_assignments())

func initialize_actor(actor: Dictionary) -> void:
	actor["needs"] = Needs.build_full_needs(_content)
	actor["needsAccumulator"] = Needs.build_full_accumulator(_content)

func decay(actor: Dictionary) -> void:
	Needs.apply_tick(actor, {"rates": _rates, "day_length_ticks": DAY_TICKS})

func register_source(kind: String, cell: Vector3i) -> bool:
	if not _sources.has(kind) or not _grid.walkable(cell):
		return false
	_sources[kind][cell] = true
	return true

func remove_source(kind: String, cell: Vector3i) -> bool:
	return _sources.has(kind) and _sources[kind].erase(cell)

func protected_cell(cell: Vector3i) -> bool:
	return _sources["water"].has(cell) or _sources["rest"].has(cell)

func _cell(item: Dictionary) -> Vector3i:
	return Vector3i(item["x"], item["y"], item.get("z", 0))

func _best_food(cell: Vector3i) -> Dictionary:
	var best: Dictionary = {}
	var rank := 0
	var ledger := _scheduler.queue.get_reservation_table()
	for item in _items.get_items():
		if _cell(item) != cell or int(item["count"]) <= 0 or ledger.is_reserved("item:" + String(item["id"])):
			continue
		var satiety := int(_content.get_entry("items", item["kind"]).get("satiety", 0))
		if satiety > rank or (satiety > 0 and satiety == rank and String(item["id"]) < String(best["id"])):
			best = item
			rank = satiety
	return best

func ranks(kind: String) -> Dictionary:
	var result: Dictionary = {}
	if kind != "food":
		return result
	var ledger := _scheduler.queue.get_reservation_table()
	for item in _items.get_items():
		var cell := _cell(item)
		if not _grid.walkable(cell) or int(item["count"]) <= 0 or ledger.is_reserved("item:" + String(item["id"])):
			continue
		var satiety := int(_content.get_entry("items", item["kind"]).get("satiety", 0))
		if satiety > 0:
			result[cell] = maxi(int(result.get(cell, 0)), satiety)
	return result

func candidates(kind: String) -> Array[Vector3i]:
	var result: Array[Vector3i] = []
	if kind == "food":
		result.assign(ranks(kind).keys())
	elif _sources.has(kind):
		for cell: Vector3i in _sources[kind]:
			if _grid.walkable(cell):
				result.append(cell)
	return result

func valid(job: Dictionary) -> bool:
	var kind: String = KIND.get(job["kind"], "")
	var target: Vector3i = job["target"]
	if not _grid.walkable(target):
		return false
	if kind == "food":
		return not _best_food(target).is_empty()
	return _sources.has(kind) and _sources[kind].has(target)

func consume(actor: Dictionary, job: Dictionary) -> bool:
	if not valid(job) or _cell(actor) != job["target"]:
		return false
	var kind: String = KIND[job["kind"]]
	var definition: Dictionary = _definitions[kind]
	var restore := int(definition["restore"])
	if kind == "food":
		var item := _best_food(job["target"])
		if item.is_empty():
			return false
		restore = int(_content.get_entry("items", item["kind"]).get("satiety", 0))
		_items.remove_ground_item_units(item["id"], 1)
	# Original NeedsSystem restores to the source value, not adds to it.
	actor["needs"][kind] = mini(int(definition["full"]), restore)
	return true

func _claimed() -> Dictionary:
	var result: Dictionary = {}
	for job in _scheduler.queue.get_jobs(false):
		if KIND.has(job["kind"]) and job["status"] in ["queued", "active"]:
			result[job["target"]] = true
	return result

func _routable(_target: Vector3i) -> Callable:
	return _grid.walkable

func _reason(worker: String, reason: String) -> void:
	reasons[worker] = reason

func _alert(worker: String, kind: String) -> void:
	alerts.append({"worker": worker, "kind": kind})

func _resume(_worker: String) -> void:
	# Interrupted construction is reissued by ConstructionGiver, with site
	# progress intact, rather than pinning a stale delivery assignment.
	pass

func dispose() -> void:
	giver = null
	_interrupt = Callable()
