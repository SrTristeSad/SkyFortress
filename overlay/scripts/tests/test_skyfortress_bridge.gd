extends SceneTree
const Bridge = preload("res://scripts/skyfortress/bridge.gd")
const Main = preload("res://scripts/skyfortress/main.gd")

func _initialize() -> void:
	var a := Bridge.new()
	var b := Bridge.new()
	if not a.start(42) or not b.start(42):
		quit(1)
		return
	var before := a.world.state_hash()
	var snapshot := a.world.get_view_snapshot()
	var valid := snapshot.has("ids") and a.world.state_hash() == before
	valid = valid and Bridge.to_scene(Vector3i(2, 3, 4)) == Vector3(2, -4, 3)
	for i in 20:
		a.world.tick()
		b.world.tick()
	valid = valid and a.world.state_hash() == b.world.state_hash()
	a.close()
	b.close()
	if not valid:
		quit(1)
		return
	print("test_skyfortress_bridge: PASS")
	quit(0)
