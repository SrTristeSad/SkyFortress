extends Node3D
const Bridge = preload("res://scripts/skyfortress/bridge.gd")
const View = preload("res://scripts/skyfortress/view.gd")
const ORDERS := ["chop", "forage", "dig", "build", "build", "zone_add", "remove_object"]
const OBJECTS := ["", "", "", "wooden_wall", "stone_wall", "", ""]
var bridge := Bridge.new()
var view: View
var camera: Camera3D
var status: Label
var selector: OptionButton
var accumulator: float = 0.0
var paused: bool = false
var message: String = "Clique no terreno para designar uma ordem."

func _ready() -> void:
	if not bridge.start():
		get_tree().quit(1)
		return
	view = View.new()
	add_child(view)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-55, -35, 0)
	light.shadow_enabled = true
	add_child(light)
	camera = Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 25.0
	add_child(camera)
	var center := Vector3(bridge.world.get_map_width() * 0.5, 0, bridge.world.get_map_height() * 0.5)
	camera.position = center + Vector3(18, 32, 18)
	camera.look_at(center)
	camera.make_current()
	var layer := CanvasLayer.new()
	add_child(layer)
	var panel := PanelContainer.new()
	panel.position = Vector2(12, 12)
	layer.add_child(panel)
	var content := VBoxContainer.new()
	panel.add_child(content)
	selector = OptionButton.new()
	for title in ["Cortar arvore", "Coletar frutos", "Escavar", "Parede madeira", "Parede pedra", "Estoque", "Remover"]:
		selector.add_item(title)
	content.add_child(selector)
	var pause := CheckButton.new()
	pause.text = "Pausar"
	pause.toggled.connect(func(value: bool) -> void: paused = value)
	content.add_child(pause)
	status = Label.new()
	content.add_child(status)
	refresh()

func _process(delta: float) -> void:
	if camera == null:
		return
	var direction := Vector2.ZERO
	if Input.is_physical_key_pressed(KEY_W): direction.y -= 1
	if Input.is_physical_key_pressed(KEY_S): direction.y += 1
	if Input.is_physical_key_pressed(KEY_A): direction.x -= 1
	if Input.is_physical_key_pressed(KEY_D): direction.x += 1
	var forward := camera.global_basis.z
	forward.y = 0.0
	camera.position += (camera.global_basis.x * direction.x + forward.normalized() * direction.y) * delta * camera.size
	if paused:
		return
	accumulator = minf(accumulator + delta, 0.5)
	var changed := false
	while accumulator >= 0.1:
		bridge.world.tick()
		accumulator -= 0.1
		changed = true
	if changed:
		refresh()

func _unhandled_input(event: InputEvent) -> void:
	if camera == null or not event is InputEventMouseButton or not event.pressed:
		return
	if event.button_index == MOUSE_BUTTON_WHEEL_UP:
		camera.size = maxf(6.0, camera.size * 0.9)
	elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		camera.size = minf(100.0, camera.size * 1.1)
	elif event.button_index == MOUSE_BUTTON_LEFT:
		var hit: Variant = Plane(Vector3.UP, 0).intersects_ray(camera.project_ray_origin(event.position), camera.project_ray_normal(event.position))
		if hit == null:
			return
		var point: Vector3 = hit
		var cell := Vector3i(roundi(point.x), roundi(point.z), 0)
		if cell.x < 0 or cell.y < 0 or cell.x >= bridge.world.get_map_width() or cell.y >= bridge.world.get_map_height():
			return
		var index := selector.selected
		var result := bridge.command(ORDERS[index], cell, OBJECTS[index])
		message = "Ordem aceita" if result.get("ok", false) else str(result.get("rejection", result))
		refresh()

func refresh() -> void:
	var state := bridge.world.get_view_snapshot()
	view.refresh(bridge, state)
	status.text = "SkyFortress | Tick %d | Trabalhadores %d\n%s" % [state["tick"], state["workers_by_id"].size(), message]

func _exit_tree() -> void:
	bridge.close()
