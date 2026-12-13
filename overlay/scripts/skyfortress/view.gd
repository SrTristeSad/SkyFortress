extends Node3D
const Bridge = preload("res://scripts/skyfortress/bridge.gd")
var terrain := Node3D.new()
var dynamic := Node3D.new()
var tiles_cache: Array[String] = []
var actors: Dictionary = {}
var objects_cache: Array = []
var materials: Dictionary = {}

func _ready() -> void:
	add_child(terrain)
	add_child(dynamic)

func material(color: Color) -> StandardMaterial3D:
	if not materials.has(color):
		var mat := StandardMaterial3D.new()
		mat.albedo_color = color
		materials[color] = mat
	return materials[color]

func box(parent: Node3D, pos: Vector3, size: Vector3, color: Color) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	node.mesh = mesh
	node.material_override = material(color)
	parent.add_child(node)
	node.position = pos
	return node

func clear_nodes(parent: Node3D) -> void:
	for child in parent.get_children():
		parent.remove_child(child)
		child.queue_free()

func refresh(bridge: Bridge, state: Dictionary) -> void:
	var tiles := bridge.world.get_tiles()
	var width := bridge.world.get_map_width()
	var height := bridge.world.get_map_height()
	if tiles != tiles_cache:
		tiles_cache = tiles.duplicate()
		clear_nodes(terrain)
		var buckets: Dictionary = {}
		for y in height:
			for x in width:
				var kind := tiles[y * width + x]
				if not buckets.has(kind):
					buckets[kind] = []
				buckets[kind].append(Vector3(x, -0.25, y))
		for kind: String in buckets:
			var color := Color("76945c")
			match kind:
				"water": color = Color("467d9d")
				"rock": color = Color("777e83")
				"tree": color = Color("386c42")
			var mesh := BoxMesh.new()
			mesh.size = Vector3(0.99, 0.5, 0.99)
			mesh.material = material(color)
			var batch := MultiMesh.new()
			batch.transform_format = MultiMesh.TRANSFORM_3D
			batch.mesh = mesh
			var positions: Array = buckets[kind]
			batch.instance_count = positions.size()
			for i in positions.size():
				batch.set_instance_transform(i, Transform3D(Basis.IDENTITY, positions[i]))
			var draw := MultiMeshInstance3D.new()
			draw.multimesh = batch
			terrain.add_child(draw)
			if kind == "tree":
				for p: Vector3 in positions:
					box(terrain, p + Vector3(0, 0.85, 0), Vector3(0.22, 1.2, 0.22), Color("79573a"))
					box(terrain, p + Vector3(0, 1.65, 0), Vector3(0.82, 0.85, 0.82), color)
	var objects := bridge.world.get_objects()
	var current := [objects, state["construction_sites"], state["items"], state["zones"]]
	if current != objects_cache:
		objects_cache = current.duplicate(true)
		clear_nodes(dynamic)
		for record: Dictionary in objects:
			if int(record.get("z", 0)) == 0:
				box(dynamic, Vector3(record["x"], 0.5, record["y"]), Vector3(0.82, 1, 0.82), Color("a8aeb4") if record["kind"] == "stone_wall" else Color("b38c56"))
		for site: Dictionary in state["construction_sites"]:
			var cell: Vector3i = site["origin"]
			if cell.z == 0:
				box(dynamic, Bridge.to_scene(cell) + Vector3(0, 0.07, 0), Vector3(0.91, 0.14, 0.91), Color("f2bd58"))
		for item: Dictionary in state["items"]:
			if int(item.get("z", 0)) == 0:
				box(dynamic, Vector3(item["x"], 0.13, item["y"]), Vector3(0.32, 0.24, 0.32), Color("aa7748"))
		for zone: Dictionary in state["zones"]:
			if int(zone.get("z", 0)) == 0 and not zone.has("kind"):
				var w := int(zone["width"])
				var h := int(zone["height"])
				box(dynamic, Vector3(float(zone["x"]) + (w-1)*0.5, 0.025, float(zone["y"]) + (h-1)*0.5), Vector3(w-0.08, 0.05, h-0.08), Color("849bb0"))
	var live := {}
	for i in state["ids"].size():
		if int(state["z"][i]) != 0:
			continue
		var id: String = state["ids"][i]
		live[id] = true
		if not actors.has(id):
			actors[id] = box(self, Vector3.ZERO, Vector3(0.42, 0.8, 0.42), Color("e8d08b") if int(state["worker"][i]) == 1 else Color("b55348"))
		var actor: Node3D = actors[id]
		actor.position = Vector3(state["x"][i], 0.4, state["y"][i])
	for id in actors.keys():
		if not live.has(id):
			actors[id].queue_free()
			actors.erase(id)
