extends RefCounted
## Versioned, detached structural checkpoint. Native Variant data, not JSON.
## Decode creates a new grid and publishes nothing on error.
const Grid = preload("res://scripts/core/skyfortress/structural_grid.gd")
const VERSION := 1

static func encode(grid: Grid) -> Dictionary:
	var size := grid.dimensions()
	var foundation: Array[Vector2i] = []
	for y in size.y:
		for x in size.x:
			var cell := Vector2i(x, y)
			if grid.has_foundation(cell):
				foundation.append(cell)
	return {"version": VERSION, "size": size, "foundation": foundation, "blocks": grid.blocks()}

static func decode(data: Dictionary) -> Dictionary:
	if typeof(data.get("version")) != TYPE_INT or data["version"] != VERSION:
		return {"ok": false, "reason": "version"}
	if typeof(data.get("size")) != TYPE_VECTOR3I or typeof(data.get("foundation")) != TYPE_ARRAY or typeof(data.get("blocks")) != TYPE_ARRAY:
		return {"ok": false, "reason": "shape"}
	var size: Vector3i = data["size"]
	if size.x < 1 or size.y < 1 or size.z < 2 or size.x > 256 or size.y > 256 or size.z > 64 or size.x * size.y * size.z > Grid.MAX_CELLS:
		return {"ok": false, "reason": "bounds"}
	if data["foundation"].size() > size.x * size.y or data["blocks"].size() > size.x * size.y * size.z:
		return {"ok": false, "reason": "capacity"}
	var ground: Array[Vector2i] = []
	var seen_ground: Dictionary = {}
	for value in data["foundation"]:
		if typeof(value) != TYPE_VECTOR2I:
			return {"ok": false, "reason": "foundation_type"}
		var cell: Vector2i = value
		if cell.x < 0 or cell.y < 0 or cell.x >= size.x or cell.y >= size.y or seen_ground.has(cell):
			return {"ok": false, "reason": "foundation_bounds_or_duplicate"}
		seen_ground[cell] = true
		ground.append(cell)
	var grid := Grid.new(size, ground)
	var candidate: Dictionary = {}
	for value in data["blocks"]:
		if typeof(value) != TYPE_DICTIONARY or typeof(value.get("cell")) != TYPE_VECTOR3I or typeof(value.get("kind")) != TYPE_STRING:
			return {"ok": false, "reason": "block_type"}
		var cell: Vector3i = value["cell"]
		var kind: String = value["kind"]
		if not grid.contains(cell) or not kind in Grid.KINDS or candidate.has(cell):
			return {"ok": false, "reason": "block_invalid"}
		candidate[cell] = kind
	# Validate the complete graph instead of replaying order-sensitive builds.
	# A lateral floor can sort before its anchor in a legitimate checkpoint.
	var restored := grid.restore_initial_blocks(candidate)
	if not restored:
		return {"ok": false, "reason": "unsupported"}
	return {"ok": true, "grid": grid}
