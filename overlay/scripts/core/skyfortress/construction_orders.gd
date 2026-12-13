extends RefCounted
## Above-ground build order adapter. Reuses Deepholm's site records and reservations.
## Materials must be in caller custody; deposit returns accepted quantity.
## No worker AI, inventory or scheduler is duplicated here.
const Grid = preload("res://scripts/core/skyfortress/structural_grid.gd")
const Sites = preload("res://scripts/core/objects/construction_site.gd")
const Reservations = preload("res://scripts/core/jobs/reservation_table.gd")
const DEFINITIONS := {
	"wall": {"item": "stone", "quantity": 2, "ticks": 20},
	"floor": {"item": "wood", "quantity": 1, "ticks": 10},
	"stair": {"item": "wood", "quantity": 2, "ticks": 20},
}

var _grid: Grid
var _sites := Sites.new()
var _reservations: Reservations
var _occupied: Callable
var completion_guard: Callable = Callable()

## occupied(cell) is a read-only query of actual actor occupancy.
func _init(grid: Grid, reservations: Reservations, occupied: Callable) -> void:
	assert(occupied.is_valid())
	_grid = grid
	_reservations = reservations
	_occupied = occupied

func _cell_key(cell: Vector3i) -> String:
	return "sky:block:%d:%d:%d" % [cell.x, cell.y, cell.z]

func _owner(id: String) -> String:
	return "sky:site:" + id

func _worker_key(worker: String) -> String:
	return "sky:builder:" + worker

func list() -> Array[Dictionary]:
	return _sites.list()

func get_site(id: String) -> Dictionary:
	return _sites.get_site(id)

func preview(cell: Vector3i, kind: String) -> Dictionary:
	var result := _grid.preview_build(cell, kind)
	if not result["ok"]:
		return result
	if _reservations.is_reserved(_cell_key(cell)):
		return {"ok": false, "reason": "reserved"}
	return {"ok": true}

func submit(cell: Vector3i, kind: String) -> Dictionary:
	var result := preview(cell, kind)
	if not result["ok"]:
		return result
	var definition: Dictionary = DEFINITIONS[kind]
	var site := _sites.create(kind, cell, "", [{"item": definition["item"], "quantity": definition["quantity"]}], definition["ticks"], 1)
	var id: String = site["id"]
	if not _reservations.acquire(_cell_key(cell), _owner(id)):
		_sites.remove(id)
		return {"ok": false, "reason": "reserved"}
	return {"ok": true, "site_id": id}

## Only a caller holding actual items may invoke this. No stock is manufactured.
func deposit(id: String, item: String, quantity: int) -> int:
	return _sites.deposit(id, item, quantity)

func claim(id: String, worker: String) -> bool:
	if worker.is_empty() or not _sites.has(id):
		return false
	var site := _sites.get_site(id)
	if not _sites.materials_met(site):
		return false
	if not _grid.preview_build(site["origin"], site["kind"])["ok"]:
		return false
	if not _reservations.acquire(_worker_key(worker), _owner(id)):
		return false
	if not _sites.add_builder(id, worker):
		_reservations.release(_worker_key(worker), _owner(id))
		return false
	return true

func interrupt(id: String, worker: String) -> bool:
	if not _sites.has(id) or not worker in _sites.builder_ids(id):
		return false
	_sites.remove_builder(id, worker)
	_reservations.release(_worker_key(worker), _owner(id))
	return true

## Caller must give the worker's actual current cell. Work is limited to one
## simulation tick per call and a reachable, adjacent standing cell (same level
## or directly above/below). No teleporting a builder into the site.
func work_tick(id: String, worker: String, position: Vector3i) -> Dictionary:
	var site := _sites.get_site(id)
	if site.is_empty():
		return {"ok": false, "reason": "unknown_site"}
	if not worker in _sites.builder_ids(id) or _reservations.owner(_worker_key(worker)) != _owner(id):
		return {"ok": false, "reason": "unassigned"}
	if not _sites.materials_met(site):
		return {"ok": false, "reason": "materials_missing"}
	var cell: Vector3i = site["origin"]
	var offset := cell - position
	if absi(offset.x) + absi(offset.y) + absi(offset.z) != 1 or not _grid.walkable(position):
		return {"ok": false, "reason": "not_adjacent"}
	var check := _grid.preview_build(cell, site["kind"])
	if not check["ok"]:
		return check
	if bool(_occupied.call(cell)):
		return {"ok": false, "reason": "actor_on_site"}
	if int(site["progress"]) + 1 >= int(site["build_ticks"]) and completion_guard.is_valid():
		var veto: String = completion_guard.call(cell, site["kind"])
		if not veto.is_empty():
			return {"ok": false, "reason": veto}
	var progress := _sites.add_progress(id, 1)
	if progress < int(site["build_ticks"]):
		return {"ok": true, "completed": false, "progress": progress}
	var result := _grid.build(cell, site["kind"])
	if not result["ok"]:
		return result
	# Deposited materials are consumed once by the completed block.
	_close(id)
	return {"ok": true, "completed": true, "cell": cell}

func _close(id: String) -> void:
	_reservations.release_all(_owner(id))
	_sites.remove(id)

## Caller must return these physical items to the world exactly once.
func cancel(id: String) -> Dictionary:
	var site := _sites.get_site(id)
	if site.is_empty():
		return {"ok": false, "reason": "unknown_site", "refund": []}
	var refund: Array[Dictionary] = []
	for entry: Dictionary in site["held_materials"]:
		if int(entry["quantity"]) > 0:
			refund.append(entry.duplicate(true))
	_close(id)
	return {"ok": true, "cell": site["origin"], "refund": refund}

## After topology changes, remove impossible orders and expose their refunds.
## No retry loops, hidden resource loss or abandoned reservations.
func reconcile() -> Array[Dictionary]:
	var cancelled: Array[Dictionary] = []
	for site in _sites.list():
		var result := _grid.preview_build(site["origin"], site["kind"])
		if not result["ok"]:
			var id: String = site["id"]
			var entry := cancel(id)
			entry["site_id"] = id
			entry["reason"] = result["reason"]
			cancelled.append(entry)
	return cancelled
