extends RefCounted
const World = preload("res://scripts/core/world_state.gd")
const Scenario = preload("res://scripts/core/world/scenario_builder.gd")
const Content = preload("res://scripts/core/content/content_registry.gd")
var world: World
var sequence: int = 0

func start(seed_value: int = 42) -> bool:
	world = Scenario.build(Content.new(), Scenario.NEW_GAME_SCENARIO_ID, {"seed": seed_value, "tick_rate": 10, "incidents_enabled": false})
	return world != null

static func to_scene(cell: Vector3i) -> Vector3:
	return Vector3(cell.x, -cell.z, cell.y)

func command(kind: String, cell: Vector3i, object_kind: String = "") -> Dictionary:
	sequence += 1
	var payload := {"x": cell.x, "y": cell.y, "z": cell.z}
	if kind == "build":
		payload["kind"] = object_kind
	elif kind == "zone_add":
		payload["width"] = 1
		payload["height"] = 1
	elif kind in ["chop", "dig", "forage", "mine"]:
		payload["priority"] = 1
	return world.apply({"actor": "player", "command_id": "sky_%d" % sequence, "tick": world.get_tick(), "type": kind, "payload": payload})

func close() -> void:
	if world != null:
		world.dispose()
		world = null
