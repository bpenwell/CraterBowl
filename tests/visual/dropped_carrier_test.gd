extends "res://tests/visual/harness.gd"
## #842: the athlete keeps the same live ball and continues upfield after the peer drops.

const Driver := preload("res://tests/flow/dropped_carrier_driver.gd")

var camera: Camera3D

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	await Driver.new().run(self, port_rng.randi_range(32000, 48000), check, _capture_carrier)
	finish()

func _capture_carrier(host, carrier, name: String) -> void:
	if camera == null:
		camera = Camera3D.new()
		host.add_child(camera)
		var focus := Vector3(carrier.position.x, 0.9, -carrier.position.y - 2.0)
		camera.look_at_from_position(focus + Vector3(5.0, 3.1, 6.6), focus)
		camera.make_current()
	for frame in 12:
		await process_frame
	await capture(name)
