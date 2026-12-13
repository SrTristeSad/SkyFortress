extends RefCounted
## Reuses the original ConstructionGiver. The host supplies job queue reads,
## stockpile classification and submission callbacks. The host must bind them
## to the above-ground coordinate domain, not the underground world.
const Orders = preload("res://scripts/core/skyfortress/construction_orders.gd")
const Giver = preload("res://scripts/core/jobs/givers/construction_giver.gd")
const Sites = preload("res://scripts/core/objects/construction_site.gd")
const Items = preload("res://scripts/core/items/item_table.gd")
const Reservations = preload("res://scripts/core/jobs/reservation_table.gd")

var _giver: Giver
var _quantities := Sites.new()
var _ledger: Reservations
var _orders: Orders

func _init(orders: Orders, items: Items, ledger: Reservations, get_jobs: Callable, in_stockpile: Callable, submit_fetch: Callable, submit_work: Callable) -> void:
	_ledger = ledger
	_orders = orders
	_giver = Giver.new(_orders.list, get_jobs, items.get_items, in_stockpile, _owner, submit_fetch, submit_work, _quantities.materials_met, _quantities.remaining)

func _owner(item_id: String) -> String:
	return _ledger.owner("item:" + item_id)

## Called once by the host's simulation tick, not by a second clock.
func advance(tick: int) -> void:
	_giver.advance(tick)
