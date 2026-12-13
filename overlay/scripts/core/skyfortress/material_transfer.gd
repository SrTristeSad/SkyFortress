extends RefCounted
## Transfer boundary for an already assigned job. The original ItemTable,
## ActorInventory and shared ReservationTable remain the sole material stores.
## The caller owns job lifecycle, path execution and reservation release.
const Grid = preload("res://scripts/core/skyfortress/structural_grid.gd")
const Orders = preload("res://scripts/core/skyfortress/construction_orders.gd")
const Items = preload("res://scripts/core/items/item_table.gd")
const Inventory = preload("res://scripts/core/actors/components/inventory.gd")
const Reservations = preload("res://scripts/core/jobs/reservation_table.gd")

var _grid: Grid
var _orders: Orders
var _items: Items
var _ledger: Reservations

func _init(grid: Grid, orders: Orders, items: Items, ledger: Reservations) -> void:
	_grid = grid
	_orders = orders
	_items = items
	_ledger = ledger

func _remaining(site: Dictionary, kind: String) -> int:
	var required := 0
	var held := 0
	for entry: Dictionary in site.get("required_materials", []):
		if entry["item"] == kind:
			required += int(entry["quantity"])
	for entry: Dictionary in site.get("held_materials", []):
		if entry["item"] == kind:
			held += int(entry["quantity"])
	return maxi(0, required - held)

func _cell(record: Dictionary) -> Vector3i:
	return Vector3i(int(record["x"]), int(record["y"]), int(record.get("z", 0)))

## The caller passes the actual live actor and capacity computed by the original
## executor. Only an existing, correctly reserved source can be picked up.
func pick_up(site_id: String, job_id: String, item_id: String, actor: Dictionary, capacity: int = Inventory.HANDS_CAPACITY) -> Dictionary:
	var site := _orders.get_site(site_id)
	if site.is_empty() or job_id.is_empty():
		return {"ok": false, "reason": "invalid_job_or_site"}
	if _ledger.owner("item:" + item_id) != job_id:
		return {"ok": false, "reason": "source_not_reserved"}
	var item := _items.item_lookup(item_id)
	if item.is_empty():
		return {"ok": false, "reason": "source_missing"}
	var pos := _cell(actor)
	if pos != _cell(item) or not _grid.walkable(pos):
		return {"ok": false, "reason": "not_at_source"}
	var kind: String = item["kind"]
	var missing := maxi(0, _remaining(site, kind) - Inventory.count_of_kind(actor, kind))
	var amount := mini(missing, mini(int(item["count"]), Inventory.free_capacity(actor, capacity)))
	if amount <= 0:
		return {"ok": false, "reason": "nothing_to_pick_up"}
	_items.remove_ground_item_units(item_id, amount)
	Inventory.add_to_hands(actor, kind, amount)
	return {"ok": true, "quantity": amount, "kind": kind}

## Deposit only from actual hands; excess stays carried. Caller verifies the
## actor is still assigned to the delivery job before invoking this boundary.
func deliver(site_id: String, actor: Dictionary, kind: String) -> Dictionary:
	var site := _orders.get_site(site_id)
	if site.is_empty():
		return {"ok": false, "reason": "unknown_site"}
	var pos := _cell(actor)
	var origin: Vector3i = site["origin"]
	var delta := origin - pos
	if not _grid.walkable(pos) or absi(delta.x) + absi(delta.y) + absi(delta.z) != 1:
		return {"ok": false, "reason": "not_adjacent"}
	var held := Inventory.count_of_kind(actor, kind)
	if held <= 0:
		return {"ok": false, "reason": "not_carrying"}
	var accepted := _orders.deposit(site_id, kind, held)
	if accepted <= 0:
		return {"ok": false, "reason": "nothing_needed"}
	Inventory.remove_from_hands(actor, kind, accepted)
	return {"ok": true, "quantity": accepted}

## Cancel with physical refund at a valid standing cell. No silent loss when
## the caller has not yet found a safe drop cell after a collapse.
func cancel_at(site_id: String, drop_cell: Vector3i) -> Dictionary:
	if not _grid.walkable(drop_cell):
		return {"ok": false, "reason": "unsafe_drop"}
	var result := _orders.cancel(site_id)
	if not result["ok"]:
		return result
	var ids: Array[String] = []
	for entry: Dictionary in result["refund"]:
		ids.append(_items.place_new_ground_item(entry["item"], entry["quantity"], drop_cell))
	return {"ok": true, "item_ids": ids}
