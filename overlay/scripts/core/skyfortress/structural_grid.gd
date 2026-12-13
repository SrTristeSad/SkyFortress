extends RefCounted
## Pure above-ground topology. x/y are planar coordinates; z is elevation.
## Blocks occupy a cell; an actor stands in a free cell above a supported block.
## A stair occupies a cell but is traversable and supports the landing above.
## This is not the original underground TileGrid and does not mutate it.
const KINDS := ["wall", "floor", "stair"]
const MAX_FLOOR_SPAN := 2
const MAX_CELLS := 1048576
const OFFSETS: Array[Vector3i] = [Vector3i(-1,0,0), Vector3i(0,-1,0), Vector3i(1,0,0), Vector3i(0,1,0)]
const ABOVE := Vector3i(0,0,1)

var _size: Vector3i
var _ground: Dictionary = {}
var _blocks: Dictionary = {}
var _revision: int = 0

func _init(size: Vector3i, foundation: Array[Vector2i]) -> void:
	assert(size.x > 0 and size.y > 0 and size.z > 1)
	assert(size.x <= 256 and size.y <= 256 and size.z <= 64)
	assert(size.x * size.y * size.z <= MAX_CELLS)
	_size = size
	for cell in foundation:
		assert(cell.x >= 0 and cell.x < size.x and cell.y >= 0 and cell.y < size.y)
		_ground[cell] = true

func dimensions() -> Vector3i:
	return _size

func revision() -> int:
	return _revision

func contains(cell: Vector3i) -> bool:
	return cell.x >= 0 and cell.y >= 0 and cell.z >= 0 and cell.x < _size.x and cell.y < _size.y and cell.z < _size.z

func block_at(cell: Vector3i) -> String:
	return _blocks.get(cell, "")

func has_foundation(cell: Vector2i) -> bool:
	return _ground.has(cell)

func _flat(cell: Vector3i) -> int:
	return cell.z * _size.x * _size.y + cell.y * _size.x + cell.x

func _ordered(source: Dictionary) -> Array[Vector3i]:
	var cells: Array[Vector3i] = []
	cells.assign(source.keys())
	cells.sort_custom(func(a: Vector3i, b: Vector3i) -> bool: return _flat(a) < _flat(b))
	return cells

func blocks() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for cell in _ordered(_blocks):
		result.append({"cell": cell, "kind": _blocks[cell]})
	return result

## Compute support bottom-up. Vertical columns bear weight. Floors may extend
## horizontally at most two cells from a vertically supported block on that layer.
## Unanchored cycles do not count as support. No weight/load physics yet.
func _supported(candidate: Dictionary) -> Dictionary:
	var supported: Dictionary = {}
	var layers: Dictionary = {}
	for cell in _ordered(candidate):
		if not layers.has(cell.z):
			layers[cell.z] = []
		layers[cell.z].append(cell)
	for z in _size.z:
		if not layers.has(z):
			continue
		var distance: Dictionary = {}
		var queue: Array[Vector3i] = []
		for cell: Vector3i in layers[z]:
			var anchored := _ground.has(Vector2i(cell.x, cell.y)) if z == 0 else supported.has(cell - ABOVE)
			if anchored:
				supported[cell] = true
				distance[cell] = 0
				queue.append(cell)
		var cursor := 0
		while cursor < queue.size():
			var current := queue[cursor]
			cursor += 1
			var span := int(distance[current]) + 1
			if span > MAX_FLOOR_SPAN:
				continue
			for offset in OFFSETS:
				var next := current + offset
				if candidate.get(next, "") != "floor" or distance.has(next):
					continue
				distance[next] = span
				supported[next] = true
				queue.append(next)
	return supported

func preview_build(cell: Vector3i, kind: String) -> Dictionary:
	if not contains(cell):
		return {"ok": false, "reason": "out_of_bounds"}
	if kind not in KINDS:
		return {"ok": false, "reason": "unknown_kind"}
	if _blocks.has(cell):
		return {"ok": false, "reason": "occupied"}
	var candidate := _blocks.duplicate()
	candidate[cell] = kind
	if not _supported(candidate).has(cell):
		return {"ok": false, "reason": "unsupported"}
	return {"ok": true}

## Commit only validated blocks; preview never changes state.
func build(cell: Vector3i, kind: String) -> Dictionary:
	var result := preview_build(cell, kind)
	if result["ok"]:
		_blocks[cell] = kind
		_revision += 1
	return result

func _collapse() -> Array[Dictionary]:
	var supported := _supported(_blocks)
	var fallen: Array[Dictionary] = []
	for cell in _ordered(_blocks):
		if not supported.has(cell):
			fallen.append({"cell": cell, "kind": _blocks[cell]})
			_blocks.erase(cell)
	return fallen

func remove(cell: Vector3i) -> Dictionary:
	if not _blocks.has(cell):
		return {"ok": false, "reason": "missing_block", "collapsed": []}
	var kind: String = _blocks[cell]
	_blocks.erase(cell)
	var fallen := _collapse()
	_revision += 1
	return {"ok": true, "removed": {"cell": cell, "kind": kind}, "collapsed": fallen}

## Terrain destruction uses the same support calculation and revision boundary.
func remove_foundation(cell: Vector2i) -> Dictionary:
	if not _ground.erase(cell):
		return {"ok": false, "reason": "missing_foundation", "collapsed": []}
	var fallen := _collapse()
	_revision += 1
	return {"ok": true, "collapsed": fallen}

func walkable(cell: Vector3i) -> bool:
	if not contains(cell):
		return false
	var kind := block_at(cell)
	if not kind.is_empty() and kind != "stair":
		return false
	return _ground.has(Vector2i(cell.x, cell.y)) if cell.z == 0 else _blocks.has(cell - ABOVE)

## Deepholm's VerticalLinks names UP/DOWN for its depth axis. Our z increases
## with elevation, so its DOWN bit means an edge toward higher elevation.
func link_flags(cell: Vector3i) -> int:
	if not walkable(cell):
		return 0
	var flags := 0
	if cell.z > 0 and block_at(cell - ABOVE) == "stair" and walkable(cell - ABOVE):
		flags |= 1
	if block_at(cell) == "stair" and walkable(cell + ABOVE):
		flags |= 2
	return flags

## Loader-only atomic initialization. Never overwrite an existing or edited grid.
func restore_initial_blocks(candidate: Dictionary) -> bool:
	if _revision != 0 or not _blocks.is_empty():
		return false
	for value in candidate:
		if typeof(value) != TYPE_VECTOR3I or typeof(candidate[value]) != TYPE_STRING:
			return false
		var cell: Vector3i = value
		if not contains(cell) or not candidate[cell] in KINDS:
			return false
	if _supported(candidate).size() != candidate.size():
		return false
	_blocks = candidate.duplicate(true)
	_revision += 1
	return true

## Detached hypothetical grid for safety checks. No live mutation or revision change.
func with_block(cell: Vector3i, kind: String) -> Variant:
	if not preview_build(cell, kind)["ok"]:
		return null
	var foundation: Array[Vector2i] = []
	for key: Vector2i in _ground:
		foundation.append(key)
	var copy = get_script().new(_size, foundation)
	var candidate := _blocks.duplicate()
	candidate[cell] = kind
	if not copy.restore_initial_blocks(candidate):
		return null
	return copy
